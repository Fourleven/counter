package main

/*
#include <stdlib.h>
*/
import "C"

import (
	"context"
	"crypto/rand"
	"crypto/subtle"
	"crypto/tls"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/http/httputil"
	"net/netip"
	"net/url"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"sync"
	"syscall"
	"time"
	"unsafe"

	"tailscale.com/client/tailscale"
	"tailscale.com/ipn"
	"tailscale.com/net/netmon"
	"tailscale.com/net/netns"
	"tailscale.com/tsnet"
)

type peerInfo struct {
	ID           string   `json:"id"`
	HostName     string   `json:"hostName"`
	DNSName      string   `json:"dnsName"`
	TailscaleIPs []string `json:"tailscaleIps"`
	OS           string   `json:"os"`
	Online       bool     `json:"online"`
	Active       bool     `json:"active"`
	Tags         []string `json:"tags,omitempty"`
}

type probeState struct {
	mu             sync.Mutex
	server         *tsnet.Server
	lc             *tailscale.LocalClient
	listener       net.Listener
	localPort      int
	targetHost     string
	targetPort     int
	proxyMode      string
	proxyUser      string
	proxyPass      string
	nodeIP         string
	selfIPs        []string
	selfDNSName    string
	selfHostName   string
	tailnetName    string
	magicDNSSuffix string
	peers          []peerInfo
	phase          string
	state          string
	backendState   string
	health         []string
	selfOnline     bool
	lastStatusAt   int64
	lastError      string
	logs           []string
	ctx            context.Context
	stop           context.CancelFunc
	proxyCancel    context.CancelFunc
}

var probe probeState

func raiseOpenFileLimit() {
	var lim syscall.Rlimit
	if err := syscall.Getrlimit(syscall.RLIMIT_NOFILE, &lim); err != nil {
		return
	}
	if lim.Cur < lim.Max {
		lim.Cur = lim.Max
		_ = syscall.Setrlimit(syscall.RLIMIT_NOFILE, &lim)
	}
}

func openFDCount() int {
	entries, err := os.ReadDir("/proc/self/fd")
	if err != nil {
		return -1
	}
	return len(entries)
}

func addLog(format string, args ...any) {
	line := time.Now().Format("15:04:05") + " " + fmt.Sprintf(format, args...)
	probe.mu.Lock()
	defer probe.mu.Unlock()
	if len(probe.logs) >= 80 {
		probe.logs = append([]string(nil), probe.logs[len(probe.logs)-79:]...)
	}
	probe.logs = append(probe.logs, line)
}

func setState(state string) {
	probe.mu.Lock()
	defer probe.mu.Unlock()
	probe.state = state
}

func setPhase(phase, errText string) {
	probe.mu.Lock()
	defer probe.mu.Unlock()
	probe.phase = phase
	if errText != "" {
		detail := errText
		if probe.state != "" {
			detail += " | state=" + probe.state
		}
		if n := len(probe.logs); n > 0 {
			start := n - 12
			if start < 0 {
				start = 0
			}
			detail += " | logs=" + strings.Join(probe.logs[start:], " | ")
		}
		probe.lastError = detail
	} else {
		probe.lastError = ""
	}
}

// defaultInterfaceName reads the first default route from /proc/net/route.
// OHOS denies netlink, so this is also the name we report to netmon.
func defaultInterfaceName() string {
	data, err := os.ReadFile("/proc/net/route")
	if err != nil {
		return "wlan0"
	}
	for i, line := range strings.Split(string(data), "\n") {
		if i == 0 || strings.TrimSpace(line) == "" {
			continue
		}
		fields := strings.Fields(line)
		if len(fields) >= 2 && fields[1] == "00000000" {
			return fields[0]
		}
	}
	return "wlan0"
}

// outboundIPv4 asks the kernel to pick the source address for a UDP socket.
// A UDP dial performs no I/O and is allowed on OHOS even when netlink is not.
func outboundIPv4(target string) net.IP {
	conn, err := net.DialTimeout("udp4", target, 2*time.Second)
	if err != nil {
		return nil
	}
	defer conn.Close()
	if addr, ok := conn.LocalAddr().(*net.UDPAddr); ok {
		if !addr.IP.IsLoopback() && !addr.IP.IsUnspecified() {
			return addr.IP
		}
	}
	return nil
}

// OHOS blocks NETLINK_ROUTE for app processes, so Go's net.Interfaces and
// net.Interface.Addrs both fail with "route ip+net: netlinkrib: permission
// denied". tailscale's netmon has a platform hook for exactly this case.
// Report one synthetic default interface with the source address chosen by
// the kernel; magicsock can then advertise an endpoint and use DERP.
func registerOHOSInterfaces(localIP net.IP, logf func(string, ...any)) {
	if localIP == nil {
		localIP = outboundIPv4("8.8.8.8:80")
	}
	if localIP == nil {
		logf("ohos interfaces: no outbound IPv4; netmon fallback unavailable")
		return
	}
	name := defaultInterfaceName()
	netmon.RegisterInterfaceGetter(func() ([]netmon.Interface, error) {
		return []netmon.Interface{
			{
				Interface: &net.Interface{
					Index: 1,
					MTU:   1500,
					Name:  name,
					Flags: net.FlagUp,
				},
				AltAddrs: []net.Addr{&net.IPNet{
					IP:   localIP.To4(),
					Mask: net.CIDRMask(24, 32),
				}},
			},
			{
				Interface: &net.Interface{
					Index: 2,
					MTU:   65536,
					Name:  "lo",
					Flags: net.FlagUp | net.FlagLoopback,
				},
				AltAddrs: []net.Addr{&net.IPNet{
					IP:   net.IPv4(127, 0, 0, 1),
					Mask: net.CIDRMask(8, 32),
				}},
			},
		}, nil
	})
	logf("ohos interfaces: %s %s", name, localIP)
}

func blockingHealth(health []string) []string {
	out := make([]string, 0, len(health))
	for _, item := range health {
		lower := strings.ToLower(item)
		// OHOS does not expose the platform DNS configuration to Tailscale.
		// The daemon reports this as a Health entry even though the tunnel is
		// Running and Hermes is reachable; it must not mask real tunnel health.
		if strings.Contains(lower, "getting os base config is not supported") ||
			strings.Contains(lower, "failed to fetch the dns configuration of your device") {
			continue
		}
		out = append(out, item)
	}
	return out
}

func statusJSON() string {
	probe.mu.Lock()
	defer probe.mu.Unlock()
	blocking := blockingHealth(probe.health)
	payload := map[string]any{
		"phase":          probe.phase,
		"state":          probe.state,
		"localPort":      probe.localPort,
		"proxyMode":      probe.proxyMode,
		"proxyUser":      probe.proxyUser,
		"proxyPass":      probe.proxyPass,
		"targetHost":     probe.targetHost,
		"targetPort":     probe.targetPort,
		"nodeIP":         probe.nodeIP,
		"selfIPs":        probe.selfIPs,
		"selfDNSName":    probe.selfDNSName,
		"selfHostName":   probe.selfHostName,
		"tailnetName":    probe.tailnetName,
		"magicDNSSuffix": probe.magicDNSSuffix,
		"peers":          probe.peers,
		"backendState":   probe.backendState,
		"health":         probe.health,
		"healthBlocking": blocking,
		"selfOnline":     probe.selfOnline,
		"lastStatusAt":   probe.lastStatusAt,
		"lastError":      probe.lastError,
		"logs":           strings.Join(probe.logs, "\n"),
	}
	b, _ := json.Marshal(payload)
	return string(b)
}

func refreshNetworkStatus(lc *tailscale.LocalClient) {
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	st, err := lc.Status(ctx)
	if err != nil {
		addLog("status error: %v", err)
		return
	}
	selfIPs := make([]string, 0, len(st.TailscaleIPs))
	for _, ip := range st.TailscaleIPs {
		if ip.IsValid() {
			selfIPs = append(selfIPs, ip.String())
		}
	}
	selfDNSName := ""
	selfHostName := ""
	if st.Self != nil {
		selfDNSName = strings.TrimSuffix(st.Self.DNSName, ".")
		selfHostName = st.Self.HostName
	}
	tailnetName := ""
	magicDNSSuffix := st.MagicDNSSuffix
	if st.CurrentTailnet != nil {
		tailnetName = st.CurrentTailnet.Name
		magicDNSSuffix = st.CurrentTailnet.MagicDNSSuffix
	}
	peers := make([]peerInfo, 0, len(st.Peer))
	for _, p := range st.Peer {
		ips := make([]string, 0, len(p.TailscaleIPs))
		for _, ip := range p.TailscaleIPs {
			if ip.IsValid() {
				ips = append(ips, ip.String())
			}
		}
		var tags []string
		if p.Tags != nil {
			for i := 0; i < p.Tags.Len(); i++ {
				tags = append(tags, p.Tags.At(i))
			}
		}
		peers = append(peers, peerInfo{
			ID:           string(p.ID),
			HostName:     p.HostName,
			DNSName:      strings.TrimSuffix(p.DNSName, "."),
			TailscaleIPs: ips,
			OS:           p.OS,
			Online:       p.Online,
			Active:       p.Active,
			Tags:         tags,
		})
	}
	selfOnline := st.Self != nil && st.Self.Online
	health := append([]string(nil), st.Health...)
	backendState := st.BackendState
	blocking := blockingHealth(health)
	probe.mu.Lock()
	probe.selfIPs = selfIPs
	probe.selfDNSName = selfDNSName
	probe.selfHostName = selfHostName
	probe.tailnetName = tailnetName
	probe.magicDNSSuffix = magicDNSSuffix
	probe.peers = peers
	probe.backendState = backendState
	probe.health = health
	probe.selfOnline = selfOnline
	probe.lastStatusAt = time.Now().UnixMilli()
	if probe.phase == "running" || probe.phase == "offline" || probe.phase == "degraded" {
		switch {
		case backendState != "Running":
			probe.phase = "offline"
		case len(blocking) > 0 || !selfOnline:
			probe.phase = "degraded"
		default:
			probe.phase = "running"
		}
	}
	probe.mu.Unlock()
	addLog("peers refreshed: %d backend=%s health=%d online=%v", len(peers), backendState, len(health), selfOnline)
}

type proxyDial func(context.Context, string, string) (net.Conn, error)

func isLoopbackHost(host string) bool {
	h := strings.ToLower(strings.Trim(host, "[]"))
	return h == "localhost" || h == "127.0.0.1" || h == "::1"
}

func currentTarget() (string, int, int, error) {
	probe.mu.Lock()
	defer probe.mu.Unlock()
	if probe.targetHost == "" || probe.targetPort < 1 || probe.targetPort > 65535 {
		return "", 0, 0, errors.New("no target")
	}
	return probe.targetHost, probe.targetPort, probe.localPort, nil
}

// proxyTargetFor maps the local Hermes entry port to the active target port,
// and leaves service ports (9131, 8642, future ones) untouched. The app's
// canonical local entry is 9119; a relay target may listen on 9121 while the
// local URL stays 127.0.0.1:9119.
func proxyTargetFor(hostport string) (string, error) {
	host, port, err := net.SplitHostPort(hostport)
	if err != nil {
		host = strings.Trim(hostport, "[]")
		port = "80"
	}
	if isLoopbackHost(host) {
		targetHost, targetPort, localPort, err := currentTarget()
		if err != nil {
			return "", err
		}
		if isLoopbackHost(targetHost) {
			return "", errors.New("refusing loopback target")
		}
		requestedPort, _ := strconv.Atoi(port)
		if requestedPort == 9119 || (localPort > 0 && requestedPort == localPort) {
			port = strconv.Itoa(targetPort)
		}
		host = targetHost
	} else if !isTailnetHost(host) {
		targetHost, _, _, err := currentTarget()
		if err != nil {
			return "", err
		}
		if !strings.EqualFold(strings.Trim(host, "[]"), strings.Trim(targetHost, "[]")) {
			return "", errors.New("target host not allowed")
		}
	}
	if host == "" {
		return "", errors.New("empty target host")
	}
	return net.JoinHostPort(host, port), nil
}

// isTailnetHost reports whether host is an IPv4 literal in the tailnet
// CGNAT range 100.64.0.0/10. The in-app browser opens tailnet pages
// (preview servers, other nodes) through this same local proxy while the
// app node is up.
func isTailnetHost(host string) bool {
	h := strings.ToLower(strings.Trim(host, "[]"))
	if len(h) > len(".ts.net") && strings.HasSuffix(h, ".ts.net") {
		return true
	}
	ip := net.ParseIP(h).To4()
	if ip == nil {
		return false
	}
	return ip[0] == 100 && ip[1] >= 64 && ip[1] <= 127
}

func copyTunnel(client, remote net.Conn) {
	const idleTimeout = 5 * time.Minute
	_ = client.SetDeadline(time.Now().Add(idleTimeout))
	_ = remote.SetDeadline(time.Now().Add(idleTimeout))
	local := net.Conn(&activityConn{Conn: client, timeout: idleTimeout})
	remote = &activityConn{Conn: remote, timeout: idleTimeout}
	done := make(chan struct{}, 2)
	go func() { _, _ = io.Copy(remote, local); done <- struct{}{} }()
	go func() { _, _ = io.Copy(local, remote); done <- struct{}{} }()
	<-done
}

// newProxyCredentials returns fresh random credentials for one proxy start.
// Only the Counter app knows them (it reads them from HermesTsnetStatus).
func newProxyCredentials() (string, string) {
	ub := make([]byte, 4)
	pb := make([]byte, 16)
	if _, err := rand.Read(ub); err != nil {
		return "", ""
	}
	if _, err := rand.Read(pb); err != nil {
		return "", ""
	}
	return "counter-" + hex.EncodeToString(ub), hex.EncodeToString(pb)
}

// proxyAuthOK checks Proxy-Authorization against the current per-start
// credentials. Every request (origin-form, absolute-form, CONNECT) must
// carry them; anything else gets 407.
func proxyAuthOK(r *http.Request) bool {
	probe.mu.Lock()
	user, pass := probe.proxyUser, probe.proxyPass
	probe.mu.Unlock()
	if user == "" || pass == "" {
		return false
	}
	h := r.Header.Get("Proxy-Authorization")
	const prefix = "Basic "
	if len(h) < len(prefix) || !strings.EqualFold(h[:len(prefix)], prefix) {
		return false
	}
	dec, err := base64.StdEncoding.DecodeString(strings.TrimSpace(h[len(prefix):]))
	if err != nil {
		return false
	}
	gotUser, gotPass, ok := strings.Cut(string(dec), ":")
	if !ok {
		return false
	}
	uOK := subtle.ConstantTimeCompare([]byte(gotUser), []byte(user)) == 1
	pOK := subtle.ConstantTimeCompare([]byte(gotPass), []byte(pass)) == 1
	return uOK && pOK
}

func newProxyHandler(dial proxyDial) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if !proxyAuthOK(r) {
			w.Header().Set("Proxy-Authenticate", `Basic realm="Counter"`)
			http.Error(w, "proxy authentication required", http.StatusProxyAuthRequired)
			return
		}
		if r.Method == http.MethodConnect {
			target, err := proxyTargetFor(r.Host)
			if err != nil {
				http.Error(w, "bad target", http.StatusBadGateway)
				return
			}
			remote, err := dial(context.Background(), "tcp", target)
			if err != nil {
				addLog("proxy CONNECT %s failed: %v", target, err)
				http.Error(w, "bad gateway", http.StatusBadGateway)
				return
			}
			hijacker, ok := w.(http.Hijacker)
			if !ok {
				_ = remote.Close()
				http.Error(w, "hijack unavailable", http.StatusInternalServerError)
				return
			}
			client, _, err := hijacker.Hijack()
			if err != nil {
				_ = remote.Close()
				return
			}
			_, _ = client.Write([]byte("HTTP/1.1 200 Connection Established\r\n\r\n"))
			copyTunnel(client, remote)
			_ = client.Close()
			_ = remote.Close()
			return
		}

		hostport := r.Host
		if r.URL.IsAbs() && r.URL.Host != "" {
			hostport = r.URL.Host
		}
		target, err := proxyTargetFor(hostport)
		if err != nil {
			http.Error(w, "bad target", http.StatusBadGateway)
			return
		}
		transport := &http.Transport{
			Proxy:              nil,
			DisableCompression: true,
			DialContext: func(ctx context.Context, network, addr string) (net.Conn, error) {
				return dial(ctx, "tcp", target)
			},
		}
		proxy := &httputil.ReverseProxy{
			Director: func(req *http.Request) {
				req.URL.Scheme = "http"
				req.URL.Host = target
			},
			Transport:     transport,
			FlushInterval: -1,
			ErrorHandler: func(w http.ResponseWriter, req *http.Request, err error) {
				addLog("proxy %s %s failed: %v", req.Method, target, err)
				http.Error(w, "bad gateway", http.StatusBadGateway)
			},
		}
		proxy.ServeHTTP(w, r)
		transport.CloseIdleConnections()
	})
}

func startLocalProxy(ctx context.Context, server *tsnet.Server, targetHost string, targetPort int, direct bool) (net.Listener, int, context.CancelFunc, error) {
	// Keep 9119 as the compatibility entry; if it is taken, use a random
	// loopback port. The proxy accepts both origin-form requests (the app's
	// existing 127.0.0.1:9119 URL) and HTTP proxy/CONNECT requests.
	listener, err := net.Listen("tcp", "127.0.0.1:9119")
	if err != nil {
		addLog("fixed port 9119 unavailable: %v; using random", err)
		listener, err = net.Listen("tcp", "127.0.0.1:0")
	}
	if err != nil {
		return nil, 0, nil, err
	}
	localPort := listener.Addr().(*net.TCPAddr).Port
	user, pass := newProxyCredentials()
	probe.mu.Lock()
	probe.localPort = localPort
	probe.proxyUser = user
	probe.proxyPass = pass
	probe.mu.Unlock()
	proxyCtx, proxyCancel := context.WithCancel(ctx)
	var dial proxyDial
	if direct {
		dial = func(ctx context.Context, network, addr string) (net.Conn, error) {
			return (&net.Dialer{Timeout: 15 * time.Second}).DialContext(ctx, network, addr)
		}
	} else {
		dial = func(ctx context.Context, network, addr string) (net.Conn, error) {
			if server == nil {
				return nil, errors.New("tailnet node not started")
			}
			return server.Dial(ctx, network, addr)
		}
	}
	srv := &http.Server{Handler: newProxyHandler(dial)}
	go func() {
		err := srv.Serve(listener)
		if err != nil && !errors.Is(err, http.ErrServerClosed) && proxyCtx.Err() == nil {
			addLog("proxy serve: %v", err)
		}
	}()
	go func() {
		<-proxyCtx.Done()
		_ = srv.Close()
		_ = listener.Close()
	}()
	return listener, localPort, proxyCancel, nil
}

// activityConn keeps an otherwise idle keep-alive connection from pinning a
// file descriptor forever. WebSocket heartbeats reset the deadline.
type activityConn struct {
	net.Conn
	timeout time.Duration
}

func (c *activityConn) Read(p []byte) (int, error) {
	n, err := c.Conn.Read(p)
	if n > 0 {
		_ = c.Conn.SetDeadline(time.Now().Add(c.timeout))
	}
	return n, err
}

func (c *activityConn) Write(p []byte) (int, error) {
	n, err := c.Conn.Write(p)
	if n > 0 {
		_ = c.Conn.SetDeadline(time.Now().Add(c.timeout))
	}
	return n, err
}

func normalizeTarget(raw string, port int) (string, int, error) {
	raw = strings.TrimSpace(raw)
	if raw == "" {
		return "", port, nil
	}
	if strings.Contains(raw, "://") {
		if u, err := url.Parse(raw); err == nil && u.Hostname() != "" {
			raw = u.Hostname()
			if p := u.Port(); p != "" {
				if n, err := strconv.Atoi(p); err == nil {
					port = n
				}
			}
		}
	}
	if host, p, err := net.SplitHostPort(raw); err == nil {
		raw = host
		if n, err := strconv.Atoi(p); err == nil {
			port = n
		}
	}
	if raw == "" || port < 1 || port > 65535 {
		return "", 0, errors.New("invalid target")
	}
	return raw, port, nil
}

//export HermesTsnetStart
func HermesTsnetStart(authKey, controlURL, hostname, stateDir, targetHost *C.char, targetPort C.int) C.int {
	raiseOpenFileLimit()
	probe.mu.Lock()
	if probe.server != nil {
		probe.mu.Unlock()
		return C.int(-2)
	}
	probe.mu.Unlock()

	auth := C.GoString(authKey)
	control := C.GoString(controlURL)
	host := C.GoString(hostname)
	dir := C.GoString(stateDir)
	targetName := C.GoString(targetHost)
	port := int(targetPort)
	if auth == "" || dir == "" {
		setPhase("error", "invalid arguments")
		return C.int(-3)
	}
	if targetName != "" {
		normalized, normalizedPort, err := normalizeTarget(targetName, port)
		if err != nil {
			setPhase("error", "invalid target: "+err.Error())
			return C.int(-3)
		}
		targetName = normalized
		port = normalizedPort
	}
	if targetName == "" && port != 0 {
		setPhase("error", "invalid target")
		return C.int(-3)
	}
	if host == "" {
		host = "hermes-app"
	}
	if err := os.MkdirAll(filepath.Join(dir, "tmp"), 0o700); err != nil {
		setPhase("error", "mkdir state: "+err.Error())
		return C.int(-4)
	}
	_ = os.Setenv("HOME", dir)
	_ = os.Setenv("TMPDIR", filepath.Join(dir, "tmp"))
	// The probe has no TUN interface and no Tailscale routes to avoid, but
	// netns's Control hook binds control connections to an interface it
	// chooses. On OHOS that choice times out even though the system route
	// works (openssl to the same IPv4 succeeds). Use the plain system dialer.
	netns.SetEnabled(false)
	addLog("netns disabled")

	controlHost := "controlplane.tailscale.com"
	if control != "" {
		if u, err := url.Parse(control); err == nil && u.Hostname() != "" {
			controlHost = u.Hostname()
		}
	}
	preflightCtx, preflightCancel := context.WithTimeout(context.Background(), 20*time.Second)
	defer preflightCancel()
	addLog("preflight dns %s", controlHost)
	var controlIPv4 netip.Addr
	if ips, err := net.DefaultResolver.LookupNetIP(preflightCtx, "ip4", controlHost); err != nil {
		addLog("preflight dns4 error: %v", err)
	} else if len(ips) > 0 {
		controlIPv4 = ips[0]
		addLog("preflight dns4 ok: %v", ips)
	} else {
		addLog("preflight dns4 empty")
	}
	if controlIPv4.IsValid() {
		addLog("preflight using IPv4 %s", controlIPv4)
	}
	preflightAddr := net.JoinHostPort(controlHost, "443")
	if controlIPv4.IsValid() {
		preflightAddr = net.JoinHostPort(controlIPv4.String(), "443")
	}
	addLog("preflight tcp %s", preflightAddr)
	var localIPv4 net.IP
	if conn, err := (&net.Dialer{}).DialContext(preflightCtx, "tcp", preflightAddr); err != nil {
		addLog("preflight tcp error: %v", err)
	} else {
		addLog("preflight tcp ok: local=%s remote=%s", conn.LocalAddr(), conn.RemoteAddr())
		if addr, ok := conn.LocalAddr().(*net.TCPAddr); ok {
			localIPv4 = addr.IP
		}
		_ = conn.Close()
	}
	addLog("preflight tls %s", preflightAddr)
	if conn, err := tls.DialWithDialer(&net.Dialer{}, "tcp", preflightAddr, &tls.Config{ServerName: controlHost}); err != nil {
		addLog("preflight tls error: %v", err)
	} else {
		addLog("preflight tls ok: version=%x cipher=%x", conn.ConnectionState().Version, conn.ConnectionState().CipherSuite)
		_ = conn.Close()
	}

	server := &tsnet.Server{
		AuthKey:    auth,
		Hostname:   host,
		Dir:        dir,
		ControlURL: control,
	}
	server.Logf = addLog
	server.UserLogf = addLog
	registerOHOSInterfaces(localIPv4, addLog)
	setPhase("starting", "")
	setState("start")
	if err := server.Start(); err != nil {
		setPhase("error", "start: "+err.Error())
		_ = server.Close()
		return C.int(-5)
	}
	ctx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
	defer cancel()
	lc, err := server.LocalClient()
	if err != nil {
		setPhase("error", "localclient: "+err.Error())
		_ = server.Close()
		return C.int(-6)
	}
	watcher, err := lc.WatchIPNBus(ctx, ipn.NotifyInitialState|ipn.NotifyNoPrivateKeys)
	if err != nil {
		setPhase("error", "watch: "+err.Error())
		_ = server.Close()
		return C.int(-6)
	}
	defer watcher.Close()
	for {
		n, err := watcher.Next()
		if err != nil {
			setPhase("error", "up: "+err.Error())
			_ = server.Close()
			return C.int(-6)
		}
		if n.ErrMessage != nil {
			addLog("backend error: %s", *n.ErrMessage)
			setPhase("error", "backend: "+*n.ErrMessage)
			_ = server.Close()
			return C.int(-6)
		}
		if n.BrowseToURL != nil {
			addLog("auth URL: %s", *n.BrowseToURL)
			setState("needs-login")
		}
		if n.State != nil {
			st := n.State.String()
			setState(st)
			addLog("state: %s", st)
			if *n.State == ipn.Running {
				break
			}
		}
	}
	nodeIP := ""
	if v4, _ := server.TailscaleIPs(); v4.IsValid() {
		nodeIP = v4.String()
	}
	proxyCtx, proxyCancel := context.WithCancel(context.Background())
	probe.mu.Lock()
	probe.server = server
	probe.lc = lc
	probe.listener = nil
	probe.localPort = 0
	probe.targetHost = targetName
	probe.targetPort = port
	probe.proxyMode = "tsnet"
	probe.nodeIP = nodeIP
	probe.phase = "running"
	probe.lastError = ""
	probe.ctx = proxyCtx
	probe.stop = proxyCancel
	probe.proxyCancel = nil
	probe.mu.Unlock()
	if targetName != "" {
		listener, localPort, listenerCancel, err := startLocalProxy(proxyCtx, server, targetName, port, false)
		if err != nil {
			setPhase("error", "listen proxy: "+err.Error())
			_ = server.Close()
			proxyCancel()
			return C.int(-7)
		}
		probe.mu.Lock()
		probe.listener = listener
		probe.localPort = localPort
		probe.proxyCancel = listenerCancel
		probe.mu.Unlock()
	}
	refreshNetworkStatus(lc)
	go func() {
		ticker := time.NewTicker(15 * time.Second)
		defer ticker.Stop()
		for {
			select {
			case <-proxyCtx.Done():
				return
			case <-ticker.C:
				refreshNetworkStatus(lc)
			}
		}
	}()
	probe.mu.Lock()
	localPort := probe.localPort
	probe.mu.Unlock()
	return C.int(localPort)
}

//export HermesTsnetSetTarget
func HermesTsnetSetTarget(targetHost *C.char, targetPort C.int) C.int {
	name := C.GoString(targetHost)
	port := int(targetPort)
	normalized, normalizedPort, err := normalizeTarget(name, port)
	if err != nil {
		return C.int(-3)
	}
	name = normalized
	port = normalizedPort
	if name == "" || port < 1 || port > 65535 {
		return C.int(-3)
	}
	probe.mu.Lock()
	server := probe.server
	ctx := probe.ctx
	old := probe.listener
	oldCancel := probe.proxyCancel
	if server == nil || ctx == nil {
		probe.mu.Unlock()
		return C.int(-2)
	}
	probe.listener = nil
	probe.proxyCancel = nil
	probe.localPort = 0
	probe.targetHost = name
	probe.targetPort = port
	probe.proxyMode = "tsnet"
	probe.mu.Unlock()
	if oldCancel != nil {
		oldCancel()
	}
	if old != nil {
		_ = old.Close()
	}
	listener, localPort, listenerCancel, err := startLocalProxy(ctx, server, name, port, false)
	if err != nil {
		setPhase("error", "listen proxy: "+err.Error())
		return C.int(-7)
	}
	probe.mu.Lock()
	probe.listener = listener
	probe.localPort = localPort
	probe.proxyCancel = listenerCancel
	probe.phase = "running"
	probe.lastError = ""
	probe.mu.Unlock()
	addLog("target set: %s:%d", name, port)
	return C.int(localPort)
}

//export HermesDirectProxyStart
func HermesDirectProxyStart(targetHost *C.char, targetPort C.int) C.int {
	name := C.GoString(targetHost)
	port := int(targetPort)
	normalized, normalizedPort, err := normalizeTarget(name, port)
	if err != nil {
		return C.int(-3)
	}
	name = normalized
	port = normalizedPort
	if name == "" || port < 1 || port > 65535 {
		return C.int(-3)
	}
	probe.mu.Lock()
	old := probe.listener
	oldCancel := probe.proxyCancel
	server := probe.server
	probe.listener = nil
	probe.proxyCancel = nil
	probe.localPort = 0
	probe.targetHost = name
	probe.targetPort = port
	probe.proxyMode = "direct"
	probe.mu.Unlock()
	if oldCancel != nil {
		oldCancel()
	}
	if old != nil {
		_ = old.Close()
	}
	listener, localPort, listenerCancel, err := startLocalProxy(context.Background(), server, name, port, true)
	if err != nil {
		setPhase("error", "listen direct proxy: "+err.Error())
		return C.int(-7)
	}
	probe.mu.Lock()
	probe.listener = listener
	probe.localPort = localPort
	probe.proxyCancel = listenerCancel
	probe.phase = "running"
	probe.lastError = ""
	probe.mu.Unlock()
	addLog("direct proxy started: %s:%d local=%d", name, port, localPort)
	return C.int(localPort)
}

//export HermesDirectProxyStop
func HermesDirectProxyStop() C.int {
	probe.mu.Lock()
	listener := probe.listener
	cancel := probe.proxyCancel
	server := probe.server
	probe.listener = nil
	probe.proxyCancel = nil
	probe.localPort = 0
	probe.proxyMode = ""
	probe.proxyUser = ""
	probe.proxyPass = ""
	probe.targetHost = ""
	probe.targetPort = 0
	if server == nil {
		probe.phase = "stopped"
	}
	probe.mu.Unlock()
	if cancel != nil {
		cancel()
	}
	if listener != nil {
		_ = listener.Close()
	}
	addLog("direct proxy stopped")
	return C.int(0)
}

//export HermesTsnetStop
func HermesTsnetStop() C.int {
	probe.mu.Lock()
	stop := probe.stop
	listener := probe.listener
	proxyCancel := probe.proxyCancel
	server := probe.server
	probe.stop = nil
	probe.ctx = nil
	probe.lc = nil
	probe.listener = nil
	probe.proxyCancel = nil
	probe.server = nil
	probe.localPort = 0
	probe.targetHost = ""
	probe.targetPort = 0
	probe.proxyMode = ""
	probe.proxyUser = ""
	probe.proxyPass = ""
	probe.nodeIP = ""
	probe.selfIPs = nil
	probe.selfDNSName = ""
	probe.selfHostName = ""
	probe.tailnetName = ""
	probe.magicDNSSuffix = ""
	probe.peers = nil
	probe.backendState = ""
	probe.health = nil
	probe.selfOnline = false
	probe.lastStatusAt = 0
	probe.phase = "stopped"
	probe.lastError = ""
	probe.mu.Unlock()
	if stop != nil {
		stop()
	}
	if proxyCancel != nil {
		proxyCancel()
	}
	if listener != nil {
		_ = listener.Close()
	}
	if server != nil {
		_ = server.Close()
	}
	return C.int(0)
}

//export HermesTsnetStatus
func HermesTsnetStatus() *C.char {
	return C.CString(statusJSON())
}

// HermesTsnetRefresh forces one immediate LocalClient.Status read instead of
// waiting for the 15 s background ticker. Used on foreground resume.
//
//export HermesTsnetRefresh
func HermesTsnetRefresh() C.int {
	probe.mu.Lock()
	lc := probe.lc
	probe.mu.Unlock()
	if lc == nil {
		return C.int(-1)
	}
	refreshNetworkStatus(lc)
	return C.int(0)
}

//export HermesTsnetFreeString
func HermesTsnetFreeString(value *C.char) {
	C.free(unsafe.Pointer(value))
}

//export HermesTsnetLocalPort
func HermesTsnetLocalPort() C.int {
	probe.mu.Lock()
	defer probe.mu.Unlock()
	return C.int(probe.localPort)
}

func main() {
	if len(os.Args) > 1 && os.Args[1] == "selfcheck" {
		fmt.Println(statusJSON())
		if err := errors.New("noop"); err != nil {
			_ = err
		}
	}
}

/// Shared, agent-agnostic identity and ownership contracts.
///
/// These are deliberately plain values: the room UI still talks to Hermes, but
/// new code should depend on these instead of Hermes profiles.
library;

enum AgentSourceType { hermesInstance, acpAgent, workbench }

enum RoomMemberRole { owner, lead, worker, reviewer, observer }

enum WorkspaceMode { readWrite, readOnly }

enum TaskStatus { proposed, inProgress, review, done, blocked, failed }

/// A child task may never exceed the permission mode of its parent.
enum PermissionMode {
  supervised,
  autoAcceptEdits,
  auto,
  full;

  int get rank => index;

  bool isWithin(PermissionMode parent) => rank <= parent.rank;
}

final class AgentMember {
  const AgentMember({
    required this.memberId,
    required this.agentId,
    required this.endpointId,
    required this.sourceType,
    required this.displayName,
    required this.role,
    this.capabilities = const {},
    this.status = 'offline',
    this.orgId,
    this.reportsTo,
    this.workspaceIds = const {},
  });

  final String memberId;
  final String agentId;
  final String endpointId;
  final AgentSourceType sourceType;
  final String displayName;
  final RoomMemberRole role;
  final Set<String> capabilities;
  final String status;
  final String? orgId;
  final String? reportsTo;
  final Set<String> workspaceIds;
}

final class AgentWorkspace {
  const AgentWorkspace({
    required this.workspaceId,
    required this.hostId,
    required this.label,
    required this.ownerMemberId,
    this.repo = '',
    this.branch = '',
    this.worktree = '',
    this.mode = WorkspaceMode.readWrite,
    this.leaseUntil,
    this.isolation = 'worktree',
  });

  final String workspaceId;
  final String hostId;
  final String label;
  final String ownerMemberId;
  final String repo;
  final String branch;
  final String worktree;
  final WorkspaceMode mode;
  final DateTime? leaseUntil;
  final String isolation;

  /// One writer at a time. A missing owner or an expired lease grants nothing.
  bool canWrite(String memberId, DateTime now) {
    if (mode != WorkspaceMode.readWrite || ownerMemberId != memberId) {
      return false;
    }
    return leaseUntil == null || now.isBefore(leaseUntil!);
  }
}

final class AgentTask {
  const AgentTask({
    required this.taskId,
    required this.createdBy,
    required this.ownerMemberId,
    required this.workspaceId,
    required this.scopePaths,
    this.parentTaskId,
    this.assigneeMemberId,
    this.reviewerMemberId,
    this.approverMemberId,
    this.status = TaskStatus.proposed,
    this.dependencies = const {},
    this.leaseUntil,
    this.permissionMode = PermissionMode.supervised,
    this.artifacts = const [],
  });

  final String taskId;
  final String? parentTaskId;
  final String createdBy;
  final String ownerMemberId;
  final String? assigneeMemberId;
  final String? reviewerMemberId;
  final String? approverMemberId;
  final String workspaceId;
  final List<String> scopePaths;
  final TaskStatus status;
  final Set<String> dependencies;
  final DateTime? leaseUntil;
  final PermissionMode permissionMode;
  final List<String> artifacts;
}

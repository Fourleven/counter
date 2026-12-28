import 'package:flutter_test/flutter_test.dart';

import 'package:hermes_android/core/agents/agent_contract.dart';

void main() {
  test('room roles distinguish lead, worker and review', () {
    expect(
      RoomMemberRole.values,
      containsAll([
        RoomMemberRole.lead,
        RoomMemberRole.worker,
        RoomMemberRole.reviewer,
        RoomMemberRole.observer,
      ]),
    );
  });

  test('child task permission cannot exceed parent', () {
    expect(PermissionMode.supervised.isWithin(PermissionMode.auto), isTrue);
    expect(PermissionMode.auto.isWithin(PermissionMode.supervised), isFalse);
    expect(PermissionMode.full.isWithin(PermissionMode.full), isTrue);
  });

  test('workspace has one writer and read-only blocks writes', () {
    final now = DateTime.utc(2026, 12, 28, 12);
    final workspace = AgentWorkspace(
      workspaceId: 'w1',
      hostId: 'local',
      label: 'counter',
      ownerMemberId: 'shuo',
      leaseUntil: now.add(const Duration(minutes: 5)),
    );
    expect(workspace.canWrite('shuo', now), isTrue);
    expect(workspace.canWrite('wang', now), isFalse);
    expect(
      workspace.canWrite('shuo', now.add(const Duration(minutes: 6))),
      isFalse,
    );

    const readOnly = AgentWorkspace(
      workspaceId: 'w2',
      hostId: 'local',
      label: 'readonly',
      ownerMemberId: 'shuo',
      mode: WorkspaceMode.readOnly,
    );
    expect(readOnly.canWrite('shuo', now), isFalse);
  });

  test('member keeps source endpoint and org separate', () {
    const member = AgentMember(
      memberId: 'm-shuo',
      agentId: 'shuo',
      endpointId: 'local-hermes',
      sourceType: AgentSourceType.hermesInstance,
      displayName: '朔',
      role: RoomMemberRole.lead,
      orgId: 'shuo',
      reportsTo: 'owner',
      workspaceIds: {'counter'},
    );
    expect(member.endpointId, 'local-hermes');
    expect(member.sourceType, AgentSourceType.hermesInstance);
    expect(member.role, RoomMemberRole.lead);
  });
}

class WorkspacePreview {
  const WorkspacePreview({required this.id, required this.name, this.location});

  factory WorkspacePreview.fromJson(Map<String, dynamic> row) =>
      WorkspacePreview(
        id: row['id'] as String,
        name: row['name'] as String,
        location: row['location'] as String?,
      );

  final String id;
  final String name;
  final String? location;
}

class WorkspaceMembership {
  const WorkspaceMembership({
    required this.workspaceId,
    required this.clerkUserId,
  });

  final String workspaceId;
  final String clerkUserId;
}

typedef IdentityActor = ({bool isParent, String? childId});
typedef GoogleAttempt<T> = ({Future<T?> result, void Function() cancel});
typedef GoogleSignIn = GoogleAttempt<IdentityActor>;
typedef WorkspaceAccess = ({IdentityActor actor, DateTime expiresAt});

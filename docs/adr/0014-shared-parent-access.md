# ADR 0014 · Shared parent access

**Status** · Accepted, 2026-12-01

The family owner invites another adult from **Settings → Parents & access** by entering an email and selecting children. The owner shares the link manually. The link contains a random token in the web URL fragment. PostgreSQL stores its hash and the invitation expires after seven days. Cancellation, replacement and successful acceptance invalidate the link. Acceptance requires a matching verified Firebase email and consumes the invitation in the same transaction as creating the membership and grants.

Each Firebase account belongs to one family. A waiting registration can accept an invitation. An existing approved account keeps its own household. A revoked parent can rejoin the same household with a new invitation. Installation administration and family ownership are separate permissions.

Child grants limit profile, device, policy, assignment, progress and learning-record access. Pairing and shared workspaces created by an invited parent inherit these grants. Removing a child grant revokes their affected devices and outstanding pairing codes. Removing a parent also closes that parent's draft jobs. Assignments, exercises and learning records remain in the family.

Parents share reviewed Library activities. Invited parents can create activities and assign them to children they manage. They can edit, disable or delete their own activities while those activities have no active assignment for a child outside their scope. Adding children, managing parent grants and exporting or deleting child data remain family-owner actions.

The schema baseline includes invitations, grants and author and device links. Existing parent registrations retain ownership of their households. The local web origin is used for links created locally. Both parents must be able to reach the host in the invite URL.

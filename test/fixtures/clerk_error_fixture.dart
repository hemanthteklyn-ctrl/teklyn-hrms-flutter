import 'package:clerk_auth/clerk_auth.dart' as clerk;
// The pinned SDK exposes these payloads on ClerkError, but does not export their constructors.
// ignore: implementation_imports
import 'package:clerk_auth/src/models/api/external_error.dart';

clerk.ClerkError clerkResponseError(
  String code,
  String message, {
  Map<String, dynamic>? meta,
}) => clerk.ClerkError.from(
  ExternalErrorCollection(
    errors: [ExternalError(message: message, code: code, meta: meta)],
  ),
);

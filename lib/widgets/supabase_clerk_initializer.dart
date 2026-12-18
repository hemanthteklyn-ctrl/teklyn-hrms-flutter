import 'package:clerk_flutter/clerk_flutter.dart';
import 'package:flutter/material.dart';

import '../config/clerk_config.dart';
import '../config/supabase_config.dart';

/// Initializes Supabase directly below [ClerkAuth] so the `accessToken` callback
/// always resolves [ClerkAuth.of(context, listen: false)] from a valid context
/// within the [ClerkAuth] widget subtree.
class SupabaseClerkInitializer extends StatefulWidget {
  const SupabaseClerkInitializer({
    super.key,
    required this.child,
    this.enableSupabaseInit = true,
  });

  final Widget child;
  final bool enableSupabaseInit;

  @override
  State<SupabaseClerkInitializer> createState() =>
      _SupabaseClerkInitializerState();
}

class _SupabaseClerkInitializerState extends State<SupabaseClerkInitializer> {
  @override
  void initState() {
    super.initState();
    if (widget.enableSupabaseInit) {
      SupabaseConfig.initialize(accessTokenProvider: _readClerkAccessToken);
    }
  }

  Future<String?> _readClerkAccessToken() async {
    final clerkAuthState = mounted
        ? ClerkAuth.of(context, listen: false)
        : ClerkConfig.authStateOrNull;
    if (clerkAuthState == null ||
        !clerkAuthState.isSignedIn ||
        clerkAuthState.session == null) {
      return null;
    }

    return ClerkConfig.getSupabaseAccessToken(overrideState: clerkAuthState);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../common/app_colors.dart';
import '../../common_widget/round_button.dart';
import '../../core/app_strings.dart';
import '../../models/auth_models.dart';
import '../../services/auth_service.dart';
import '../../services/biometric_service.dart';

/// Covers the whole app while it is locked.
///
/// It sits above the Navigator rather than being a route, so a workout left
/// open underneath is exactly where it was after the scan.
class BiometricLockGate extends StatelessWidget {
  const BiometricLockGate({
    super.key,
    required this.service,
    required this.onUsePassword,
    required this.child,
  });

  final BiometricService service;
  final Future<void> Function() onUsePassword;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: service,
      builder: (context, _) {
        final locked = service.locked;
        return Stack(
          fit: StackFit.expand,
          children: [
            // Same wrappers either way, or the Navigator would lose its state.
            ExcludeSemantics(
              excluding: locked,
              child: ExcludeFocus(excluding: locked, child: child),
            ),
            if (locked)
              BiometricLockView(
                  service: service, onUsePassword: onUsePassword),
          ],
        );
      },
    );
  }
}

class BiometricLockView extends StatefulWidget {
  const BiometricLockView({
    super.key,
    required this.service,
    required this.onUsePassword,
  });

  final BiometricService service;
  final Future<void> Function() onUsePassword;

  @override
  State<BiometricLockView> createState() => _BiometricLockViewState();
}

class _BiometricLockViewState extends State<BiometricLockView> {
  bool _scanning = false;
  bool _leaving = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _unlock());
  }

  Future<void> _unlock() async {
    if (!mounted || _scanning || _leaving) return;
    setState(() {
      _scanning = true;
      _message = null;
    });
    final result = await widget.service.unlock();
    if (!mounted) return;
    setState(() {
      _scanning = false;
      _message = biometricMessage(result);
    });
  }

  Future<void> _usePassword() async {
    setState(() => _leaving = true);
    try {
      await widget.onUsePassword();
    } finally {
      if (mounted) setState(() => _leaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Material(
      color: colors.surface,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
          child: Column(
            children: [
              Expanded(
                child: Center(
                  child: SingleChildScrollView(
                    child: Column(
                      children: [
                        ValueListenableBuilder<CurrentUser?>(
                          valueListenable: AuthService.instance.currentUser,
                          builder: (context, user, _) => _identity(user),
                        ),
                        const SizedBox(height: 40),
                        Semantics(
                          button: true,
                          label: tr('btn_biometric_unlock'),
                          child: InkResponse(
                            onTap: _scanning || _leaving ? null : _unlock,
                            radius: 52,
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Icon(Icons.fingerprint,
                                  size: 72, color: colors.primary1),
                            ),
                          ),
                        ),
                        if (_message != null) ...[
                          const SizedBox(height: 12),
                          Text(
                            _message!,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                                color: colors.textSecondary, fontSize: 13),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              if (_leaving)
                SizedBox(
                  height: 98,
                  child: Center(
                    child: CircularProgressIndicator(color: colors.primary1),
                  ),
                )
              else ...[
                // Its own node: otherwise a screen reader is told the whole
                // screen is this button.
                Semantics(
                  container: true,
                  child: RoundButton(
                    title: tr('btn_biometric_unlock'),
                    onPressed: _scanning ? null : _unlock,
                  ),
                ),
                TextButton(
                  onPressed: _scanning ? null : _usePassword,
                  child: Text(
                    tr('btn_use_password'),
                    style: TextStyle(color: colors.textPrimary, fontSize: 14),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _identity(CurrentUser? user) {
    final colors = context.colors;
    final url = user?.profile?.avatarUrl;
    final placeholder = Image.asset('assets/img/u2.png', fit: BoxFit.cover);
    return Column(
      children: [
        ClipOval(
          child: SizedBox(
            width: 88,
            height: 88,
            child: url == null
                ? placeholder
                : CachedNetworkImage(
                    imageUrl: url,
                    // The path names the upload; the signature after it rotates.
                    cacheKey: 'lock-avatar-${Uri.parse(url).path}',
                    fit: BoxFit.cover,
                    placeholder: (_, __) =>
                        ColoredBox(color: colors.surfaceVariant),
                    errorWidget: (_, __, ___) => placeholder,
                  ),
          ),
        ),
        const SizedBox(height: 16),
        Text(tr('title_welcome_back'),
            style: TextStyle(color: colors.textSecondary, fontSize: 14)),
        const SizedBox(height: 4),
        Text(
          user?.displayName ?? '',
          textAlign: TextAlign.center,
          style: TextStyle(
              color: colors.textPrimary,
              fontSize: 20,
              fontWeight: FontWeight.w700),
        ),
      ],
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/constants/app_brand.dart';
import '../../../core/widgets/lunarleaf_logo.dart';
import '../models/privacy_lock_config.dart';
import '../services/privacy_lock_controller.dart';

/// Wraps the app shell with lifecycle-aware App Lock enforcement.
class AppLockGate extends StatefulWidget {
  const AppLockGate({
    super.key,
    required this.controller,
    required this.child,
  });

  final PrivacyLockController controller;
  final Widget child;

  @override
  State<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends State<AppLockGate> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      widget.controller.onAppBackgrounded();
    } else if (state == AppLifecycleState.resumed) {
      widget.controller.onAppResumed();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        if (!widget.controller.isAppLocked) {
          return widget.child;
        }
        return _FullScreenLockOverlay(controller: widget.controller);
      },
    );
  }
}

class _FullScreenLockOverlay extends StatefulWidget {
  const _FullScreenLockOverlay({required this.controller});

  final PrivacyLockController controller;

  @override
  State<_FullScreenLockOverlay> createState() => _FullScreenLockOverlayState();
}

class _FullScreenLockOverlayState extends State<_FullScreenLockOverlay> {
  String _pin = '';
  final TextEditingController _passwordCtrl = TextEditingController();
  String? _errorMessage;
  bool _obscurePassword = true;
  bool _checkingBiometric = false;

  @override
  void initState() {
    super.initState();
    if (widget.controller.config.biometricEnabled &&
        widget.controller.biometricAvailable) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _tryBiometric());
    }
  }

  @override
  void dispose() {
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _tryBiometric() async {
    if (_checkingBiometric || !mounted) return;
    setState(() => _checkingBiometric = true);
    final ok = await widget.controller.unlockAppWithBiometrics();
    if (!mounted) return;
    setState(() {
      _checkingBiometric = false;
      if (!ok) {
        _errorMessage = 'Biometric check canceled. Enter your passcode.';
      }
    });
  }

  void _appendDigit(String digit) {
    if (_pin.length >= 6) return;
    HapticFeedback.selectionClick();
    setState(() {
      _pin += digit;
      _errorMessage = null;
    });
    if (widget.controller.unlockAppWithPasscode(_pin)) {
      return;
    }
    if (_pin.length == 6) {
      _rejectPin();
    }
  }

  void _backspace() {
    if (_pin.isEmpty) return;
    setState(() {
      _pin = _pin.substring(0, _pin.length - 1);
      _errorMessage = null;
    });
  }

  void _submitPin() {
    if (_pin.length < 4) {
      setState(() => _errorMessage = 'Enter at least 4 digits');
      return;
    }
    if (!widget.controller.unlockAppWithPasscode(_pin)) {
      _rejectPin();
    }
  }

  void _rejectPin() {
    HapticFeedback.heavyImpact();
    setState(() {
      _pin = '';
      _errorMessage = 'Incorrect PIN. Please try again.';
    });
  }

  void _submitPassword() {
    final text = _passwordCtrl.text;
    if (text.trim().isEmpty) {
      setState(() => _errorMessage = 'Please enter your password');
      return;
    }
    if (!widget.controller.unlockAppWithPasscode(text)) {
      HapticFeedback.heavyImpact();
      setState(() {
        _errorMessage = 'Incorrect password. Please try again.';
        _passwordCtrl.clear();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final config = widget.controller.config;
    final showBiometric =
        config.biometricEnabled && widget.controller.biometricAvailable;

    return Scaffold(
      key: const ValueKey('app_lock_screen'),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const LunarLeafLogo(size: 56, borderRadius: 16),
                  const SizedBox(height: 10),
                  Text(
                    '${AppBrand.fullName} Locked',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    config.lockKind == AppLockKind.pin
                        ? 'Enter your PIN to continue reading'
                        : 'Enter your password to continue reading',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 18),
                  if (config.lockKind == AppLockKind.pin) ...[
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        for (var i = 0; i < 6; i++)
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 140),
                            margin: const EdgeInsets.symmetric(horizontal: 7),
                            width: 14,
                            height: 14,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: i < _pin.length
                                  ? scheme.primary
                                  : scheme.outlineVariant.withValues(alpha: 0.45),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 22,
                      child: _errorMessage != null
                          ? Text(
                              _errorMessage!,
                              key: const ValueKey('app_lock_error_text'),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: scheme.error,
                                fontWeight: FontWeight.w600,
                              ),
                            )
                          : null,
                    ),
                    const SizedBox(height: 14),
                    _PinKeypad(
                      onDigit: _appendDigit,
                      onBackspace: _backspace,
                      onBiometric: showBiometric ? _tryBiometric : null,
                    ),
                    const SizedBox(height: 12),
                    FilledButton.tonal(
                      key: const ValueKey('app_lock_submit_pin'),
                      onPressed: _pin.length >= 4 ? _submitPin : null,
                      child: const Text('Unlock'),
                    ),
                  ] else ...[
                    TextField(
                      key: const ValueKey('app_lock_password_field'),
                      controller: _passwordCtrl,
                      obscureText: _obscurePassword,
                      autofocus: true,
                      onSubmitted: (_) => _submitPassword(),
                      decoration: InputDecoration(
                        labelText: 'Password',
                        errorText: _errorMessage,
                        border: const OutlineInputBorder(),
                        suffixIcon: IconButton(
                          onPressed: () => setState(
                            () => _obscurePassword = !_obscurePassword,
                          ),
                          icon: Icon(
                            _obscurePassword
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        key: const ValueKey('app_lock_submit_password'),
                        onPressed: _submitPassword,
                        child: const Text('Unlock'),
                      ),
                    ),
                    if (showBiometric) ...[
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        key: const ValueKey('app_lock_biometric_button'),
                        onPressed: _tryBiometric,
                        icon: const Icon(Icons.fingerprint_rounded),
                        label: const Text('Unlock with Biometrics'),
                      ),
                    ],
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PinKeypad extends StatelessWidget {
  const _PinKeypad({
    required this.onDigit,
    required this.onBackspace,
    this.onBiometric,
  });

  final ValueChanged<String> onDigit;
  final VoidCallback onBackspace;
  final VoidCallback? onBiometric;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    Widget digitButton(String digit) {
      return Material(
        color: scheme.surfaceContainerHigh,
        shape: const CircleBorder(),
        child: InkWell(
          key: ValueKey('pin_key_$digit'),
          customBorder: const CircleBorder(),
          onTap: () => onDigit(digit),
          child: SizedBox(
            width: 58,
            height: 58,
            child: Center(
              child: Text(
                digit,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final row in const [
          ['1', '2', '3'],
          ['4', '5', '6'],
          ['7', '8', '9'],
        ]) ...[
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [for (final d in row) digitButton(d)],
          ),
          const SizedBox(height: 10),
        ],
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            SizedBox(
              width: 58,
              height: 58,
              child: onBiometric != null
                  ? IconButton(
                      key: const ValueKey('app_lock_biometric_button'),
                      tooltip: 'Unlock with Fingerprint / Face ID',
                      onPressed: onBiometric,
                      icon: Icon(
                        Icons.fingerprint_rounded,
                        size: 28,
                        color: scheme.primary,
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
            digitButton('0'),
            SizedBox(
              width: 58,
              height: 58,
              child: IconButton(
                key: const ValueKey('pin_key_backspace'),
                tooltip: 'Delete digit',
                onPressed: onBackspace,
                icon: const Icon(Icons.backspace_outlined),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Reusable dialog to set or update a PIN or Password (used for both App Lock
/// and Private Shelf Vault setup).
class PasscodeSetupResult {
  const PasscodeSetupResult({required this.passcode, required this.kind});

  final String passcode;
  final AppLockKind kind;
}

Future<PasscodeSetupResult?> showPasscodeSetupDialog(
  BuildContext context, {
  required String title,
  AppLockKind initialKind = AppLockKind.pin,
}) {
  return showDialog<PasscodeSetupResult>(
    context: context,
    builder: (_) => _PasscodeSetupDialog(
      title: title,
      initialKind: initialKind,
    ),
  );
}

class _PasscodeSetupDialog extends StatefulWidget {
  const _PasscodeSetupDialog({
    required this.title,
    required this.initialKind,
  });

  final String title;
  final AppLockKind initialKind;

  @override
  State<_PasscodeSetupDialog> createState() => _PasscodeSetupDialogState();
}

class _PasscodeSetupDialogState extends State<_PasscodeSetupDialog> {
  late AppLockKind _kind;
  final TextEditingController _firstCtrl = TextEditingController();
  final TextEditingController _confirmCtrl = TextEditingController();
  String? _error;

  @override
  void initState() {
    super.initState();
    _kind = widget.initialKind;
  }

  @override
  void dispose() {
    _firstCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final first = _firstCtrl.text.trim();
    final confirm = _confirmCtrl.text.trim();
    if (_kind == AppLockKind.pin) {
      if (!RegExp(r'^\d{4,6}$').hasMatch(first)) {
        setState(() => _error = 'PIN must be 4 to 6 digits');
        return;
      }
    } else if (first.length < 4) {
      setState(() => _error = 'Password must be at least 4 characters');
      return;
    }
    if (first != confirm) {
      setState(() => _error = 'Entries do not match');
      return;
    }
    Navigator.of(context).pop(PasscodeSetupResult(passcode: first, kind: _kind));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SegmentedButton<AppLockKind>(
              segments: const [
                ButtonSegment(
                  value: AppLockKind.pin,
                  label: Text('PIN'),
                  icon: Icon(Icons.dialpad_rounded, size: 16),
                ),
                ButtonSegment(
                  value: AppLockKind.password,
                  label: Text('Password'),
                  icon: Icon(Icons.password_rounded, size: 16),
                ),
              ],
              selected: {_kind},
              onSelectionChanged: (set) => setState(() {
                _kind = set.first;
                _firstCtrl.clear();
                _confirmCtrl.clear();
                _error = null;
              }),
            ),
            const SizedBox(height: 14),
            TextField(
              key: const ValueKey('passcode_setup_first'),
              controller: _firstCtrl,
              autofocus: true,
              obscureText: true,
              keyboardType: _kind == AppLockKind.pin
                  ? TextInputType.number
                  : TextInputType.text,
              inputFormatters: _kind == AppLockKind.pin
                  ? [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(6),
                    ]
                  : null,
              decoration: InputDecoration(
                labelText: _kind == AppLockKind.pin
                    ? 'Enter 4–6 digit PIN'
                    : 'Enter Password',
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('passcode_setup_confirm'),
              controller: _confirmCtrl,
              obscureText: true,
              keyboardType: _kind == AppLockKind.pin
                  ? TextInputType.number
                  : TextInputType.text,
              inputFormatters: _kind == AppLockKind.pin
                  ? [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(6),
                    ]
                  : null,
              onSubmitted: (_) => _submit(),
              decoration: InputDecoration(
                labelText: _kind == AppLockKind.pin
                    ? 'Confirm PIN'
                    : 'Confirm Password',
                errorText: _error,
                border: const OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey('passcode_setup_save'),
          onPressed: _submit,
          child: const Text('Save'),
        ),
      ],
    );
  }
}

/// Reusable dialog prompting for PIN/Password (or Biometric) before entering
/// the hidden Private Shelf Vault or disabling protection.
Future<bool> showPasscodeVerifyDialog(
  BuildContext context, {
  required String title,
  required bool Function(String candidate) onVerify,
  Future<bool> Function()? onBiometric,
  AppLockKind kind = AppLockKind.pin,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (_) => _PasscodeVerifyDialog(
      title: title,
      onVerify: onVerify,
      onBiometric: onBiometric,
      kind: kind,
    ),
  );
  return ok == true;
}

class _PasscodeVerifyDialog extends StatefulWidget {
  const _PasscodeVerifyDialog({
    required this.title,
    required this.onVerify,
    required this.kind,
    this.onBiometric,
  });

  final String title;
  final bool Function(String candidate) onVerify;
  final Future<bool> Function()? onBiometric;
  final AppLockKind kind;

  @override
  State<_PasscodeVerifyDialog> createState() => _PasscodeVerifyDialogState();
}

class _PasscodeVerifyDialogState extends State<_PasscodeVerifyDialog> {
  final TextEditingController _ctrl = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _ctrl.text.trim();
    if (text.isEmpty) {
      setState(() => _error = 'Enter your passcode');
      return;
    }
    if (widget.onVerify(text)) {
      Navigator.of(context).pop(true);
    } else {
      HapticFeedback.heavyImpact();
      setState(() {
        _error = 'Incorrect passcode';
        _ctrl.clear();
      });
    }
  }

  Future<void> _tryBiometric() async {
    final fn = widget.onBiometric;
    if (fn == null) return;
    final ok = await fn();
    if (ok && mounted) {
      Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            key: const ValueKey('verify_passcode_input'),
            controller: _ctrl,
            autofocus: true,
            obscureText: true,
            keyboardType: widget.kind == AppLockKind.pin
                ? TextInputType.number
                : TextInputType.text,
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              labelText: widget.kind == AppLockKind.pin ? 'PIN' : 'Password',
              errorText: _error,
              border: const OutlineInputBorder(),
            ),
          ),
          if (widget.onBiometric != null) ...[
            const SizedBox(height: 12),
            TextButton.icon(
              key: const ValueKey('verify_passcode_biometric'),
              onPressed: _tryBiometric,
              icon: const Icon(Icons.fingerprint_rounded),
              label: const Text('Use Biometrics'),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey('verify_passcode_confirm'),
          onPressed: _submit,
          child: const Text('Unlock'),
        ),
      ],
    );
  }
}

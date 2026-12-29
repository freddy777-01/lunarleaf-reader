import 'package:flutter/material.dart';

import '../../library/presentation/library_controller.dart';
import '../services/privacy_lock_controller.dart';
import 'app_lock_screen.dart';
import 'private_shelf_screen.dart';

/// Privacy & Security settings screen for App Lock (PIN/Password + Biometric),
/// background auto-relock timeout, and Hidden Private Shelf Vault configuration.
class PrivacySettingsScreen extends StatelessWidget {
  const PrivacySettingsScreen({
    super.key,
    required this.libraryController,
  });

  final LibraryController libraryController;

  static const Map<int, String> _timeoutLabels = {
    0: 'Immediately when leaving app',
    30: 'After 30 seconds',
    60: 'After 1 minute',
    300: 'After 5 minutes',
  };

  Future<void> _toggleAppLock(
    BuildContext context,
    PrivacyLockController ctrl,
    bool enable,
  ) async {
    if (enable) {
      final setup = await showPasscodeSetupDialog(
        context,
        title: 'Set App Lock Passcode',
        initialKind: ctrl.config.lockKind,
      );
      if (setup == null || !context.mounted) return;
      await ctrl.enableAppLock(
        passcode: setup.passcode,
        kind: setup.kind,
        biometricEnabled: ctrl.biometricAvailable,
      );
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('App Lock enabled.')),
      );
    } else {
      final verified = await showPasscodeVerifyDialog(
        context,
        title: 'Disable App Lock',
        kind: ctrl.config.lockKind,
        onVerify: ctrl.config.verifyAppPasscode,
        onBiometric: ctrl.config.biometricEnabled && ctrl.biometricAvailable
            ? ctrl.unlockAppWithBiometrics
            : null,
      );
      if (!verified || !context.mounted) return;
      await ctrl.disableAppLock();
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('App Lock disabled.')),
      );
    }
  }

  Future<void> _changeAppPasscode(
    BuildContext context,
    PrivacyLockController ctrl,
  ) async {
    final setup = await showPasscodeSetupDialog(
      context,
      title: 'Change App Lock Passcode',
      initialKind: ctrl.config.lockKind,
    );
    if (setup == null || !context.mounted) return;
    await ctrl.enableAppLock(
      passcode: setup.passcode,
      kind: setup.kind,
      biometricEnabled: ctrl.config.biometricEnabled,
    );
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('App Lock passcode updated.')),
    );
  }

  Future<void> _togglePrivateShelfProtection(
    BuildContext context,
    PrivacyLockController ctrl,
    bool enable,
  ) async {
    if (enable) {
      final setup = await showPasscodeSetupDialog(
        context,
        title: 'Set Private Shelf Passcode',
        initialKind: ctrl.config.privateShelfKind,
      );
      if (setup == null || !context.mounted) return;
      await ctrl.configurePrivateShelf(
        enabled: true,
        passcode: setup.passcode,
        kind: setup.kind,
      );
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Private Shelf password protection enabled.')),
      );
    } else {
      final verified = await showPasscodeVerifyDialog(
        context,
        title: 'Remove Private Shelf Lock',
        kind: ctrl.config.privateShelfKind,
        onVerify: ctrl.verifyPrivateShelfPasscode,
      );
      if (!verified || !context.mounted) return;
      await ctrl.configurePrivateShelf(enabled: false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = PrivacyLockScope.of(context);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Privacy & App Lock')),
      body: ListenableBuilder(
        listenable: ctrl,
        builder: (context, _) {
          final cfg = ctrl.config;
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
            children: [
              Text(
                'App Lock',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Card(
                child: Column(
                  children: [
                    SwitchListTile(
                      key: const ValueKey('app_lock_enable_switch'),
                      secondary: const Icon(Icons.lock_outline_rounded),
                      title: const Text('Require PIN / Password'),
                      subtitle: Text(
                        cfg.isAppLockConfigured
                            ? 'Protected with ${cfg.lockKind.label}'
                            : 'Lock LunarLeaf Reader when opening or returning',
                      ),
                      value: cfg.isAppLockConfigured,
                      onChanged: (v) => _toggleAppLock(context, ctrl, v),
                    ),
                    if (cfg.isAppLockConfigured) ...[
                      const Divider(height: 1, indent: 56),
                      ListTile(
                        leading: const Icon(Icons.password_rounded),
                        title: const Text('Change Passcode'),
                        subtitle: Text('Current: ${cfg.lockKind.label}'),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => _changeAppPasscode(context, ctrl),
                      ),
                      const Divider(height: 1, indent: 56),
                      SwitchListTile(
                        key: const ValueKey('biometric_enable_switch'),
                        secondary: const Icon(Icons.fingerprint_rounded),
                        title: const Text('Biometric Unlock'),
                        subtitle: Text(
                          ctrl.biometricAvailable
                              ? 'Use Fingerprint or Face ID to unlock'
                              : 'Biometric hardware not enrolled on this device',
                        ),
                        value: cfg.biometricEnabled && ctrl.biometricAvailable,
                        onChanged: ctrl.biometricAvailable
                            ? (v) => ctrl.setBiometricEnabled(v)
                            : null,
                      ),
                      const Divider(height: 1, indent: 56),
                      ListTile(
                        leading: const Icon(Icons.timer_outlined),
                        title: const Text('Auto-Relock Timeout'),
                        subtitle: Text(
                          _timeoutLabels[cfg.relockTimeoutSeconds] ??
                              'After ${cfg.relockTimeoutSeconds}s',
                        ),
                        trailing: DropdownButton<int>(
                          value: _timeoutLabels.containsKey(
                            cfg.relockTimeoutSeconds,
                          )
                              ? cfg.relockTimeoutSeconds
                              : 0,
                          underline: const SizedBox.shrink(),
                          items: [
                            for (final entry in _timeoutLabels.entries)
                              DropdownMenuItem(
                                value: entry.key,
                                child: Text(
                                  entry.key == 0
                                      ? 'Immediate'
                                      : entry.key < 60
                                          ? '${entry.key}s'
                                          : '${entry.key ~/ 60}m',
                                ),
                              ),
                          ],
                          onChanged: (v) {
                            if (v != null) ctrl.setRelockTimeoutSeconds(v);
                          },
                        ),
                      ),
                      const Divider(height: 1, indent: 56),
                      ListTile(
                        key: const ValueKey('lock_now_button'),
                        leading: const Icon(Icons.phonelink_lock_rounded),
                        title: const Text('Lock App Now'),
                        subtitle: const Text('Test your lock screen immediately'),
                        onTap: () {
                          Navigator.of(context).pop();
                          ctrl.lockNow();
                        },
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 22),
              Text(
                'Hidden Private Shelf',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Card(
                child: Column(
                  children: [
                    SwitchListTile(
                      key: const ValueKey('private_shelf_lock_switch'),
                      secondary: const Icon(Icons.visibility_off_outlined),
                      title: const Text('Password-Protect Private Shelf'),
                      subtitle: const Text(
                        'Require a dedicated PIN/password before viewing hidden books',
                      ),
                      value: cfg.isPrivateShelfProtected,
                      onChanged: (v) =>
                          _togglePrivateShelfProtection(context, ctrl, v),
                    ),
                    const Divider(height: 1, indent: 56),
                    ListTile(
                      key: const ValueKey('open_private_shelf_tile'),
                      leading: const Icon(Icons.enhanced_encryption_outlined),
                      title: const Text('Open Private Shelf Vault'),
                      subtitle: const Text(
                        'Tip: You can also long-press the LunarLeaf logo on the Shelf tab',
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => PrivateShelfScreen.openProtected(
                        context,
                        libraryController: libraryController,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

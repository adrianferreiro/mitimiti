import 'package:flutter/material.dart';

import '../../data/app_exception.dart';
import '../../data/auth_repository.dart';
import '../../data/profile_repository.dart';
import '../dialogs.dart';
import '../theme.dart';
import 'notifications_screen.dart';

/// Nombre, contraseña, notificaciones, cierre de sesión y eliminar la cuenta.
class AccountScreen extends StatefulWidget {
  const AccountScreen({super.key, required this.auth, required this.profile});

  final AuthRepository auth;
  final ProfileRepository profile;

  @override
  State<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends State<AccountScreen> {
  late Future<String> _name = widget.profile.myDisplayName();

  Future<void> _changeName(String current) async {
    final name = await showTextPrompt(
      context,
      title: 'Tu nombre',
      label: 'Nombre',
      action: 'Guardar',
      initialValue: current,
    );
    if (name == null || name == current) return;
    final ok = await _run(() => widget.profile.updateDisplayName(name));
    if (!ok || !mounted) return;
    final future = widget.profile.myDisplayName();
    setState(() {
      _name = future;
    });
  }

  Future<void> _changePassword() async {
    final password = await showTextPrompt(
      context,
      title: 'Nueva contraseña',
      label: 'Contraseña nueva',
      action: 'Siguiente',
      obscure: true,
    );
    if (password == null || !mounted) return;
    if (password.length < 6) {
      _show('La contraseña tiene que tener al menos 6 caracteres.');
      return;
    }
    final repeated = await showTextPrompt(
      context,
      title: 'Repetí la contraseña',
      label: 'Contraseña nueva',
      action: 'Cambiar',
      obscure: true,
    );
    if (repeated == null) return;
    if (repeated != password) {
      _show('Las contraseñas no coinciden.');
      return;
    }
    if (await _run(() => widget.auth.changePassword(password))) {
      _show('Contraseña actualizada.');
    }
  }

  Future<void> _signOut() async {
    final yes = await confirm(
      context,
      title: '¿Cerrar sesión?',
      message: 'Para volver a entrar vas a necesitar tu email y contraseña.',
      action: 'Cerrar sesión',
    );
    if (!yes || !mounted) return;
    final navigator = Navigator.of(context);
    await runWithProgress(context, 'Cerrando sesión…', _endSession);
    // Recién ahora volver a la raíz, que ya muestra el login: si se vuelve
    // antes, se ve la lista de grupos mientras se cierra la sesión.
    navigator.popUntil((route) => route.isFirst);
  }

  /// Cierra la sesión. La sesión local se borra aunque falle el aviso al
  /// servidor, así que no hay error que mostrar.
  Future<void> _endSession() async {
    try {
      await widget.auth.signOut();
    } catch (_) {}
  }

  Future<void> _deleteAccount() async {
    final yes = await confirm(
      context,
      title: '¿Eliminar tu cuenta?',
      message:
          'Se borran tus datos de acceso y no vas a poder volver a entrar con '
          'esta cuenta. Tus gastos personales, tus préstamos y los grupos '
          'donde estás solo se borran. En los grupos '
          'compartidos, tus gastos y pagos quedan a nombre de "Usuario '
          'eliminado" para que el saldo de los demás no cambie.\n\n'
          'No se puede deshacer.',
      action: 'Continuar',
    );
    if (!yes || !mounted) return;
    final typed = await showTextPrompt(
      context,
      title: 'Confirmá la eliminación',
      label: 'Escribí ELIMINAR',
      action: 'Eliminar cuenta',
      uppercase: true,
    );
    if (typed == null || !mounted) return;
    if (typed.toUpperCase() != 'ELIMINAR') {
      _show('No se eliminó la cuenta: el texto no coincide.');
      return;
    }
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final deleted = await runWithProgress(
      context,
      'Eliminando cuenta…',
      () async {
        if (!await _run(widget.profile.deleteMyAccount)) return false;
        await _endSession();
        return true;
      },
    );
    if (!deleted) return;
    navigator.popUntil((route) => route.isFirst);
    messenger.showSnackBar(
      const SnackBar(content: Text('Tu cuenta fue eliminada.')),
    );
  }

  /// Corre [action] y muestra el error si falla. Devuelve si salió bien.
  Future<bool> _run(Future<void> Function() action) async {
    try {
      await action();
      return true;
    } on AppException catch (e) {
      _show(e.message);
    } catch (_) {
      _show('No se pudo conectar. Revisá tu conexión a internet.');
    }
    return false;
  }

  void _show(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Mi cuenta')),
      body: FutureBuilder<String>(
        future: _name,
        builder: (context, snapshot) {
          final name = snapshot.data;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              HighlightCard(
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 28,
                      backgroundColor: AppColors.accent,
                      foregroundColor: AppColors.ink,
                      child: Text(
                        name == null || name.isEmpty
                            ? '?'
                            : name[0].toUpperCase(),
                        style: theme.textTheme.titleLarge,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name ?? (snapshot.hasError ? '—' : '…'),
                            style: theme.textTheme.titleLarge?.copyWith(
                              color: AppColors.onInk,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            widget.auth.currentEmail ?? '',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: AppColors.onInk.withValues(alpha: 0.7),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Card(
                child: Column(
                  children: [
                    ListTile(
                      leading: const Icon(Icons.badge_outlined),
                      title: const Text('Cambiar nombre'),
                      subtitle: const Text('Es el que ven los demás'),
                      trailing: const Icon(Icons.chevron_right),
                      enabled: name != null,
                      onTap: name == null ? null : () => _changeName(name),
                    ),
                    ListTile(
                      leading: const Icon(Icons.lock_outline),
                      title: const Text('Cambiar contraseña'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: _changePassword,
                    ),
                    ListTile(
                      leading: const Icon(Icons.notifications_outlined),
                      title: const Text('Notificaciones'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) =>
                              NotificationsScreen(profile: widget.profile),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              OutlinedButton.icon(
                onPressed: _signOut,
                icon: const Icon(Icons.logout),
                label: const Text('Cerrar sesión'),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: _deleteAccount,
                style: TextButton.styleFrom(foregroundColor: AppColors.red),
                child: const Text('Eliminar cuenta'),
              ),
            ],
          );
        },
      ),
    );
  }
}

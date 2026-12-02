import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../estilos.dart';

/// Pantalla de inicio de sesión obligatoria: sin una cuenta de correo/contraseña válida
/// (creada en Firebase Authentication > Users) no se puede entrar a la app.
class LoginPage extends StatefulWidget {
  const LoginPage({super.key});
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _correo = TextEditingController();
  final _clave = TextEditingController();
  bool _verClave = false;
  bool _entrando = false;
  String? _error;

  @override
  void dispose() {
    _correo.dispose();
    _clave.dispose();
    super.dispose();
  }

  Future<void> _entrar() async {
    final correo = _correo.text.trim();
    final clave = _clave.text;
    if (correo.isEmpty || clave.isEmpty) {
      setState(() => _error = 'Completa correo y contraseña.');
      return;
    }
    setState(() {
      _entrando = true;
      _error = null;
    });
    try {
      await FirebaseAuth.instance.signInWithEmailAndPassword(email: correo, password: clave);
      // Si funciona, el StreamBuilder que envuelve a Shell (en app.dart) detecta la sesión
      // y cambia de pantalla solo; no hace falta navegar aquí.
    } on FirebaseAuthException catch (e) {
      setState(() => _error = _mensaje(e.code));
    } catch (e) {
      setState(() => _error = 'No se pudo conectar. Revisa tu internet e intenta de nuevo.');
    } finally {
      if (mounted) setState(() => _entrando = false);
    }
  }

  String _mensaje(String codigo) => switch (codigo) {
        'invalid-email' => 'El correo no es válido.',
        'user-disabled' => 'Esta cuenta está deshabilitada.',
        'user-not-found' || 'invalid-credential' || 'wrong-password' =>
          'Correo o contraseña incorrectos.',
        'too-many-requests' => 'Demasiados intentos. Espera un momento e intenta de nuevo.',
        'network-request-failed' => 'Sin conexión a internet.',
        _ => 'No se pudo iniciar sesión ($codigo).',
      };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: C.surface,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Container(
                width: 72,
                height: 72,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: C.container, borderRadius: BorderRadius.circular(16)),
                child: Icon(Icons.storefront_outlined, color: C.secondary, size: 36),
              ),
              const SizedBox(height: 20),
              Text('Control Negocios', style: hanken(22, w: FontWeight.w700), textAlign: TextAlign.center),
              const SizedBox(height: 4),
              Text('Inicia sesión para continuar', style: hanken(14, color: C.onSurfaceVar), textAlign: TextAlign.center),
              const SizedBox(height: 28),
              TextField(
                controller: _correo,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                enabled: !_entrando,
                decoration: const InputDecoration(labelText: 'Correo', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _clave,
                obscureText: !_verClave,
                textInputAction: TextInputAction.done,
                enabled: !_entrando,
                onSubmitted: (_) => _entrar(),
                decoration: InputDecoration(
                  labelText: 'Contraseña',
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    icon: Icon(_verClave ? Icons.visibility_off_outlined : Icons.visibility_outlined),
                    onPressed: () => setState(() => _verClave = !_verClave),
                  ),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(_error!, style: hanken(13, color: C.error)),
              ],
              const SizedBox(height: 20),
              SizedBox(
                height: 50,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: C.primary,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: _entrando ? null : _entrar,
                  child: _entrando
                      ? const SizedBox(
                          width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                      : Text('Entrar', style: hanken(15, w: FontWeight.w600, color: Colors.white)),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

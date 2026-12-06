import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'firebase_options.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  String? initError;
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.android,
    );
  } catch (e) {
    initError = e.toString();
  }
  runApp(PayBridgeApp(initError: initError));
}

class PayBridgeApp extends StatelessWidget {
  final String? initError;
  const PayBridgeApp({super.key, this.initError});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PayBridge Alert',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple),
        useMaterial3: true,
      ),
      home: initError != null
          ? Scaffold(
              appBar: AppBar(title: const Text('Firebase Init Error')),
              body: Padding(
                padding: const EdgeInsets.all(16),
                child: SelectableText(initError!),
              ),
            )
          : const ModeSelectorScreen(),
    );
  }
}

class ModeSelectorScreen extends StatelessWidget {
  const ModeSelectorScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('PayBridge Alert')),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.notifications_active, size: 64, color: Colors.deepPurple),
            const SizedBox(height: 16),
            const Text(
              'ഫോണിന്റെ മോഡ് തിരഞ്ഞെടുക്കുക',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 28),
            SizedBox(
              width: double.infinity,
              height: 56,
              child: FilledButton.icon(
                icon: const Icon(Icons.send),
                label: const Text('Sender Mode (മെയിൻ ഫോൺ - PhonePe)'),
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const SenderScreen()),
                  );
                },
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              height: 56,
              child: OutlinedButton.icon(
                icon: const Icon(Icons.call_received),
                label: const Text('Receiver Mode (രണ്ടാമത്തെ ഫോൺ)'),
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const ReceiverScreen()),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class SenderScreen extends StatefulWidget {
  const SenderScreen({super.key});

  @override
  State<SenderScreen> createState() => _SenderScreenState();
}

class _SenderScreenState extends State<SenderScreen> {
  static const MethodChannel _channel = MethodChannel('com.paybridge.alert/notifications');
  static const EventChannel _eventChannel = EventChannel('com.paybridge.alert/stream');

  StreamSubscription<dynamic>? _eventSub;
  bool _hasPermission = false;
  String _lastStatus = 'PhonePe നോട്ടിഫിക്കേഷനായി കാത്തിരിക്കുന്നു...';

  @override
  void initState() {
    super.initState();
    _initSender();
  }

  Future<void> _initSender() async {
    await _checkPermission(openSettingsIfMissing: true);
    _startListening();
  }

  Future<void> _checkPermission({required bool openSettingsIfMissing}) async {
    try {
      final granted = await _channel.invokeMethod<bool>('isNotificationAccessEnabled') ?? false;
      if (mounted) setState(() => _hasPermission = granted);

      if (!granted && openSettingsIfMissing) {
        await _channel.invokeMethod('openNotificationAccessSettings');
        final recheck = await _channel.invokeMethod<bool>('isNotificationAccessEnabled') ?? false;
        if (mounted) setState(() => _hasPermission = recheck);
      }
    } catch (e) {
      if (mounted) setState(() => _lastStatus = 'Permission ചെക്ക് ചെയ്യാൻ കഴിഞ്ഞില്ല: $e');
    }
  }

  void _startListening() {
    _eventSub?.cancel();
    _eventSub = _eventChannel.receiveBroadcastStream().listen((rawEvent) async {
      if (rawEvent is! Map) return;

      final pkg = (rawEvent['package'] ?? '').toString();
      if (pkg != 'com.phonepe.app') return;

      final title = (rawEvent['title'] ?? '').toString();
      final content = (rawEvent['content'] ?? '').toString();
      final combined = '$title $content';

      final isPayment = combined.contains('₹') ||
          combined.toLowerCase().contains('money received') ||
          combined.toLowerCase().contains('received');

      if (!isPayment) return;

      final docId = '${pkg}_${title}_${content}_${DateTime.now().millisecondsSinceEpoch ~/ 5000}'
          .replaceAll(RegExp(r'[^\w\-]'), '_');

      await FirebaseFirestore.instance
          .collection('payment_alerts')
          .doc(docId)
          .set({
        'package': pkg,
        'title': title,
        'content': content,
        'createdAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      if (mounted) {
        setState(() => _lastStatus = 'അയച്ചു: $title — $content');
      }
    });
  }

  @override
  void dispose() {
    _eventSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Sender Mode (PhonePe)')),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _hasPermission
                  ? 'Notification Access: അനുവദിച്ചു'
                  : 'Notification Access: നൽകിയിട്ടില്ല',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: _hasPermission ? Colors.green : Colors.red,
              ),
            ),
            const SizedBox(height: 12),
            ElevatedButton(
              onPressed: () => _checkPermission(openSettingsIfMissing: true),
              child: const Text('Notification Access Settings തുറക്കുക'),
            ),
            const SizedBox(height: 24),
            const Text('അവസാന സ്റ്റാറ്റസ്:', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Text(_lastStatus),
          ],
        ),
      ),
    );
  }
}

class ReceiverScreen extends StatelessWidget {
  const ReceiverScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Receiver Mode - Payment Alerts')),
      body: StreamBuilder<QuerySnapshot>(
        stream: FirebaseFirestore.instance
            .collection('payment_alerts')
            .orderBy('createdAt', descending: true)
            .limit(50)
            .snapshots(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(child: Text('Error: ${snapshot.error}'));
          }

          final docs = snapshot.data?.docs ?? [];
          if (docs.isEmpty) {
            return const Center(child: Text('പേയ്‌മെന്റ് അലേർട്ടുകൾ ഒന്നും വന്നിട്ടില്ല'));
          }

          return ListView.separated(
            itemCount: docs.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (context, index) {
              final data = docs[index].data() as Map<String, dynamic>? ?? {};
              final title = (data['title'] ?? 'PhonePe Alert').toString();
              final content = (data['content'] ?? '').toString();

              return ListTile(
                leading: const Icon(Icons.currency_rupee, color: Colors.green),
                title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text(content),
              );
            },
          );
        },
      ),
    );
  }
}

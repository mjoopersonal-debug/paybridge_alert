import 'dart:async';
import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:notification_listener_service/notification_listener_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp();
  runApp(const PayBridgeApp());
}

class PayBridgeApp extends StatelessWidget {
  const PayBridgeApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PayBridge Alert',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple),
        useMaterial3: true,
      ),
      home: const ModeSelectorScreen(),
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
  StreamSubscription<ServiceNotificationEvent>? _subscription;
  bool _hasPermission = false;
  String _lastStatus = 'PhonePe നോട്ടിഫിക്കേഷനായി കാത്തിരിക്കുന്നു...';

  @override
  void initState() {
    super.initState();
    _checkPermissionAndListen();
  }

  Future<void> _checkPermissionAndListen() async {
    final granted = await NotificationListenerService.isPermissionGranted();
    setState(() => _hasPermission = granted);

    if (!granted) {
      await NotificationListenerService.requestPermission();
      final recheck = await NotificationListenerService.isPermissionGranted();
      setState(() => _hasPermission = recheck);
    }

    _subscription?.cancel();
    _subscription = NotificationListenerService.notificationsStream.listen(
      (event) async {
        final pkg = event.packageName ?? '';
        if (pkg != 'com.phonepe.app') return;

        final title = event.title ?? '';
        final content = event.content ?? '';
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
          setState(() {
            _lastStatus = 'അയച്ചു: $title — $content';
          });
        }
      },
    );
  }

  @override
  void dispose() {
    _subscription?.cancel();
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
              onPressed: _checkPermissionAndListen,
              child: const Text('Permission പരിശോധിക്കുക / വീണ്ടും തുടങ്ങുക'),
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
      body: StreamBuilder<QuerySnapshot>>(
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
              final data = docs[index].data();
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

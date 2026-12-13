import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';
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
                label: const Text('Sender Mode (മെയിൻ ഫോൺ)'),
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

class AppRuleConfig {
  final String packageName;
  final String appName;
  bool enabled;
  String keyword;

  AppRuleConfig({
    required this.packageName,
    required this.appName,
    this.enabled = false,
    this.keyword = '',
  });

  Map<String, dynamic> toJson() => {
        'packageName': packageName,
        'appName': appName,
        'enabled': enabled,
        'keyword': keyword,
      };

  factory AppRuleConfig.fromJson(Map<String, dynamic> json) => AppRuleConfig(
        packageName: (json['packageName'] ?? '').toString(),
        appName: (json['appName'] ?? '').toString(),
        enabled: json['enabled'] == true,
        keyword: (json['keyword'] ?? '').toString(),
      );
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
  String _lastStatus = 'നോട്ടിഫിക്കേഷനായി കാത്തിരിക്കുന്നു...';

  // Destinations
  bool _sendToApp = true;
  bool _sendToEmail = false;
  bool _sendToTelegram = false;
  final TextEditingController _emailWebhookCtrl = TextEditingController();
  final TextEditingController _tgBotTokenCtrl = TextEditingController();
  final TextEditingController _tgChatIdCtrl = TextEditingController();

  // App Rules
  List<AppRuleConfig> _apps = [
    AppRuleConfig(
      packageName: 'com.phonepe.app',
      appName: 'PhonePe',
      enabled: true,
      keyword: 'Money received',
    ),
  ];

  @override
  void initState() {
    super.initState();
    _initSender();
  }

  Future<void> _initSender() async {
    await _loadSavedConfig();
    await _loadInstalledApps();
    await _checkPermission(openSettingsIfMissing: false);
    _startListening();
  }

  Future<void> _loadSavedConfig() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _sendToApp = prefs.getBool('sendToApp') ?? true;
      _sendToEmail = prefs.getBool('sendToEmail') ?? false;
      _sendToTelegram = prefs.getBool('sendToTelegram') ?? false;
      _emailWebhookCtrl.text = prefs.getString('emailWebhook') ?? '';
      _tgBotTokenCtrl.text = prefs.getString('tgBotToken') ?? '';
      _tgChatIdCtrl.text = prefs.getString('tgChatId') ?? '';

      final rawRules = prefs.getString('appRules');
      if (rawRules != null && rawRules.isNotEmpty) {
        final List decoded = jsonDecode(rawRules);
        final savedList = decoded.map((e) => AppRuleConfig.fromJson(Map<String, dynamic>.from(e))).toList();
        if (savedList.isNotEmpty) {
          _apps = savedList;
        }
      }
    });
  }

  Future<void> _saveConfig() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('sendToApp', _sendToApp);
    await prefs.setBool('sendToEmail', _sendToEmail);
    await prefs.setBool('sendToTelegram', _sendToTelegram);
    await prefs.setString('emailWebhook', _emailWebhookCtrl.text.trim());
    await prefs.setString('tgBotToken', _tgBotTokenCtrl.text.trim());
    await prefs.setString('tgChatId', _tgChatIdCtrl.text.trim());
    await prefs.setString('appRules', jsonEncode(_apps.map((e) => e.toJson()).toList()));
  }

  Future<void> _loadInstalledApps() async {
    try {
      final List<dynamic>? result = await _channel.invokeMethod<List<dynamic>>('getInstalledApps');
      if (result == null) return;

      final existingMap = {for (var a in _apps) a.packageName: a};
      final merged = <AppRuleConfig>[];

      final phonePe = existingMap.remove('com.phonepe.app') ??
          AppRuleConfig(packageName: 'com.phonepe.app', appName: 'PhonePe', enabled: true, keyword: 'Money received');
      merged.add(phonePe);

      for (final item in result) {
        if (item is Map) {
          final pkg = (item['packageName'] ?? '').toString();
          final name = (item['appName'] ?? pkg).toString();
          if (pkg.isEmpty || pkg == 'com.phonepe.app') continue;
          if (existingMap.containsKey(pkg)) {
            merged.add(existingMap.remove(pkg)!);
          } else {
            merged.add(AppRuleConfig(packageName: pkg, appName: name));
          }
        }
      }

      merged.addAll(existingMap.values);
      if (mounted) {
        setState(() => _apps = merged);
        await _saveConfig();
      }
    } catch (_) {}
  }

  Future<void> _openKeywordDialog(AppRuleConfig app) async {
    final ctrl = TextEditingController(text: app.keyword);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${app.appName} - Keyword'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('കീവേർഡ് ടൈപ്പ് ചെയ്യുക (എല്ലാ നോട്ടിഫിക്കേഷനും വരണമെങ്കിൽ ഒഴിഞ്ഞു വിടാം):'),
            const SizedBox(height: 10),
            TextField(
              controller: ctrl,
              decoration: const InputDecoration(
                hintText: 'ഉദാ: Money received, ₹, credited',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('OK'),
          ),
        ],
      ),
    );

    if (ok == true) {
      setState(() {
        app.keyword = ctrl.text.trim();
        app.enabled = true;
      });
      await _saveConfig();
    }
  }

  Future<void> _addCustomPackageDialog() async {
    final pkgCtrl = TextEditingController();
    final nameCtrl = TextEditingController();
    final kwCtrl = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('പുതിയ ആപ്പ് ചേർക്കുക'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              decoration: const InputDecoration(labelText: 'App Name (ഉദാ: GPay / SMS)'),
            ),
            TextField(
              controller: pkgCtrl,
              decoration: const InputDecoration(labelText: 'Package Name (ഉദാ: com.google.android.apps.nbu.paisa.user)'),
            ),
            TextField(
              controller: kwCtrl,
              decoration: const InputDecoration(labelText: 'Keyword (Optional)'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('OK'),
          ),
        ],
      ),
    );

    if (ok == true && pkgCtrl.text.trim().isNotEmpty) {
      final pkg = pkgCtrl.text.trim();
      setState(() {
        _apps.insert(
          1,
          AppRuleConfig(
            packageName: pkg,
            appName: nameCtrl.text.trim().isEmpty ? pkg : nameCtrl.text.trim(),
            enabled: true,
            keyword: kwCtrl.text.trim(),
          ),
        );
      });
      await _saveConfig();
    }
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

  double? _extractAmount(String text) {
    final match = RegExp(r'(?:₹|rs\.?|inr)\s*([0-9]+(?:\.[0-9]{1,2})?)', caseSensitive: false)
        .firstMatch(text);
    if (match != null) {
      return double.tryParse(match.group(1) ?? '');
    }
    final fallback = RegExp(r'\b([0-9]+(?:\.[0-9]{1,2})?)\b').firstMatch(text);
    if (fallback != null) {
      return double.tryParse(fallback.group(1) ?? '');
    }
    return null;
  }

  Future<String> _tryAutoVerifyOrder(String title, String content) async {
    final combined = '$title $content'.toLowerCase();
    final amount = _extractAmount('$title $content');

    try {
      final snap = await FirebaseFirestore.instance
          .collection('orders')
          .where('paymentVerified', isEqualTo: false)
          .get();

      for (final doc in snap.docs) {
        final data = doc.data();
        final status = (data['status'] ?? 'Pending').toString();
        if (status == 'Delivered' || status == 'Invalid' || status == 'Cancelled') {
          continue;
        }

        final orderTotal = (data['total'] is num)
            ? (data['total'] as num).toDouble()
            : double.tryParse((data['total'] ?? '').toString());

        final amountMatches = (amount != null && orderTotal != null)
            ? (amount - orderTotal).abs() < 0.01
            : false;

        if (!amountMatches) continue;

        final payerName = (data['payerName'] ?? '').toString().trim().toLowerCase();
        final custName = (data['name'] ?? '').toString().trim().toLowerCase();

        bool nameMatches = true;
        if (payerName.isNotEmpty) {
          nameMatches = combined.contains(payerName);
        } else if (custName.isNotEmpty) {
          nameMatches = combined.contains(custName);
        }

        if (nameMatches) {
          await doc.reference.update({
            'paymentVerified': true,
            'autoVerified': true,
            'verifiedBy': 'PayBridge',
            'verifiedAt': FieldValue.serverTimestamp(),
          });
          final pickupNo = (data['pickupNo'] ?? doc.id).toString();
          return ' | Auto-Verified: $pickupNo';
        }
      }
    } catch (e) {
      return ' | Auto-Verify Err: $e';
    }
    return '';
  }

  void _startListening() {
    _eventSub?.cancel();
    _eventSub = _eventChannel.receiveBroadcastStream().listen((rawEvent) async {
      if (rawEvent is! Map) return;

      final pkg = (rawEvent['package'] ?? '').toString();
      final title = (rawEvent['title'] ?? '').toString();
      final content = (rawEvent['content'] ?? '').toString();

      AppRuleConfig? matchedRule;
      for (final rule in _apps) {
        if (rule.enabled && rule.packageName == pkg) {
          matchedRule = rule;
          break;
        }
      }

      if (matchedRule == null) return;

      final kw = matchedRule.keyword.trim().toLowerCase();
      if (kw.isNotEmpty) {
        final hay = '$title $content'.toLowerCase();
        if (!hay.contains(kw)) return;
      }

      if (title.isEmpty && content.isEmpty) return;

      if (_sendToApp) {
        final docId = '${pkg}_${title}_${content}_${DateTime.now().millisecondsSinceEpoch ~/ 3000}'
            .replaceAll(RegExp(r'[^\w\-]'), '_');

        try {
          await FirebaseFirestore.instance
              .collection('payment_alerts')
              .doc(docId)
              .set({
            'package': pkg,
            'appName': matchedRule.appName,
            'keyword': matchedRule.keyword,
            'title': title.isNotEmpty ? title : matchedRule.appName,
            'content': content,
            'createdAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));

          final verifyInfo = await _tryAutoVerifyOrder(title, content);

          if (mounted) {
            setState(() => _lastStatus = 'അയച്ചു [${matchedRule!.appName}]: $title — $content$verifyInfo');
          }
        } catch (e) {
          if (mounted) {
            setState(() => _lastStatus = 'Firestore എറർ: $e');
          }
        }
      }
    });
  }

  @override
  void dispose() {
    _eventSub?.cancel();
    _emailWebhookCtrl.dispose();
    _tgBotTokenCtrl.dispose();
    _tgChatIdCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Sender Mode - Rules'),
        actions: [
          IconButton(
            icon: const Icon(Icons.add),
            tooltip: 'Package ചേർക്കുക',
            onPressed: _addCustomPackageDialog,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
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
          const SizedBox(height: 8),
          ElevatedButton(
            onPressed: () => _checkPermission(openSettingsIfMissing: true),
            child: const Text('Notification Access Settings തുറക്കുക'),
          ),
          const SizedBox(height: 16),
          const Text('അവസാന സ്റ്റാറ്റസ്:', style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          SelectableText(_lastStatus),
          const Divider(height: 28),

          const Text('എങ്ങോട്ട് അയക്കണം (Destination):', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          CheckboxListTile(
            title: const Text('Receiver ആപ്പിലേക്ക് (Firebase)'),
            value: _sendToApp,
            onChanged: (v) async {
              setState(() => _sendToApp = v ?? true);
              await _saveConfig();
            },
          ),
          CheckboxListTile(
            title: const Text('Email / Gmail (Webhook URL)'),
            value: _sendToEmail,
            onChanged: (v) async {
              setState(() => _sendToEmail = v ?? false);
              await _saveConfig();
            },
          ),
          if (_sendToEmail)
            Padding(
              padding: const EdgeInsets.only(left: 16, right: 16, bottom: 8),
              child: TextField(
                controller: _emailWebhookCtrl,
                decoration: const InputDecoration(
                  labelText: 'Apps Script / Webhook URL',
                  border: OutlineInputBorder(),
                ),
                onChanged: (_) => _saveConfig(),
              ),
            ),
          CheckboxListTile(
            title: const Text('Telegram Bot'),
            value: _sendToTelegram,
            onChanged: (v) async {
              setState(() => _sendToTelegram = v ?? false);
              await _saveConfig();
            },
          ),
          if (_sendToTelegram)
            Padding(
              padding: const EdgeInsets.only(left: 16, right: 16, bottom: 8),
              child: Column(
                children: [
                  TextField(
                    controller: _tgBotTokenCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Telegram Bot Token',
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (_) => _saveConfig(),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _tgChatIdCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Telegram Chat ID',
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (_) => _saveConfig(),
                  ),
                ],
              ),
            ),

          const Divider(height: 28),
          const Text('ആപ്പുകളും കീവേർഡുകളും:', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),

          ..._apps.map((app) {
            return Card(
              child: ListTile(
                title: Text(app.appName, style: const TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text(
                  '${app.packageName}\nKeyword: ${app.keyword.isEmpty ? "(എല്ലാം)" : app.keyword}',
                ),
                isThreeLine: true,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.edit),
                      tooltip: 'Keyword മാറ്റുക',
                      onPressed: () => _openKeywordDialog(app),
                    ),
                    Switch(
                      value: app.enabled,
                      onChanged: (val) async {
                        if (val && app.keyword.isEmpty) {
                          await _openKeywordDialog(app);
                        } else {
                          setState(() => app.enabled = val);
                          await _saveConfig();
                        }
                      },
                    ),
                  ],
                ),
              ),
            );
          }),
        ],
      ),
    );
  }
}

class ReceiverScreen extends StatelessWidget {
  const ReceiverScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Receiver Mode - Alerts')),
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
            return const Center(child: Text('അലേർട്ടുകൾ ഒന്നും വന്നിട്ടില്ല'));
          }

          return ListView.separated(
            itemCount: docs.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (context, index) {
              final data = docs[index].data() as Map<String, dynamic>? ?? {};
              final title = (data['title'] ?? 'Alert').toString();
              final content = (data['content'] ?? '').toString();
              final appName = (data['appName'] ?? '').toString();

              return ListTile(
                leading: const Icon(Icons.notifications_active, color: Colors.green),
                title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text(appName.isNotEmpty ? '$appName — $content' : content),
              );
            },
          );
        },
      ),
    );
  }
}

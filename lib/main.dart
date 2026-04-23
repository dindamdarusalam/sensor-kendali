import 'dart:convert';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:mqtt_client/mqtt_browser_client.dart';
import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_server_client.dart';

void main() {
  runApp(const MyApp());
}

class MqttConfig {
  // Android / iOS / Desktop1
  static const String tcpServer = 'broker.emqx.io';
  static const int tcpPort = 1883;

  // Web / Browser
  static const String wsUrl = 'wss://broker.emqx.io:8084/mqtt';
  static const int wsPort = 8084;

  static const String topicData = 'dindamdarusalam/lab/dht32/01/data';
  static const String topicStatus = 'dindamdarusalam/lab/dht32/01/status';
  static const String topicCommand = 'dindamdarusalam/lab/dht32/01/command';
  static const String topicAll = 'dindamdarusalam/lab/dht32/01/#';

  static String get brokerLabel => kIsWeb ? wsUrl : '$tcpServer:$tcpPort';
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'DHT MQTT Control',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.teal,
          brightness: Brightness.light,
        ),
        scaffoldBackgroundColor: const Color(0xFFF4F7FB),
      ),
      home: const DashboardPage(),
    );
  }
}

class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key});

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  MqttClient? _client;

  bool _connected = false;
  bool _connecting = false;

  double _temperature = 0.0;
  double _humidity = 0.0;

  String _mode = 'auto';

  bool _led1 = false;
  bool _led2 = false;
  bool _servo = false;
  int _servoAngle = 0;

  int _batasSuhu = 30;
  int _batasKelembapan = 50;

  String _lastTopic = '-';
  String _lastMessage = '-';
  String _lastUpdate = '-';
  String _connectionInfo = 'Belum terhubung';

  @override
  void initState() {
    super.initState();
    _connectMqtt();
  }

  @override
  void dispose() {
    _client?.disconnect();
    super.dispose();
  }

  bool _toBool(dynamic value) {
    if (value is bool) return value;
    if (value is int) return value != 0;
    if (value is String) {
      final v = value.toLowerCase();
      return v == 'true' || v == 'on' || v == '1';
    }
    return false;
  }

  Future<void> _connectMqtt() async {
    if (_connecting) return;

    _client?.disconnect();

    if (mounted) {
      setState(() {
        _connecting = true;
        _connected = false;
        _connectionInfo = 'Menghubungkan ke broker...';
      });
    }

    final clientId = 'flutter_${DateTime.now().millisecondsSinceEpoch}';

    late MqttClient client;

    if (kIsWeb) {
      final browserClient = MqttBrowserClient.withPort(
        MqttConfig.wsUrl,
        clientId,
        MqttConfig.wsPort,
      );

      browserClient.websocketProtocols =
          MqttClientConstants.protocolsSingleDefault;

      client = browserClient;
    } else {
      final serverClient = MqttServerClient.withPort(
        MqttConfig.tcpServer,
        clientId,
        MqttConfig.tcpPort,
      );

      client = serverClient;
    }

    client.logging(on: false);
    client.keepAlivePeriod = 20;
    client.autoReconnect = true;
    client.resubscribeOnAutoReconnect = true;

    client.onConnected = _onConnected;
    client.onDisconnected = _onDisconnected;
    client.onSubscribed = _onSubscribed;
    client.onAutoReconnect = _onAutoReconnect;
    client.onAutoReconnected = _onAutoReconnected;
    client.pongCallback = _onPong;

    client.connectionMessage = MqttConnectMessage()
        .withClientIdentifier(clientId)
        .startClean();

    try {
      final status = await client.connect();

      if (status?.state == MqttConnectionState.connected) {
        _client = client;

        _client!.updates?.listen((
          List<MqttReceivedMessage<MqttMessage>> events,
        ) {
          final recMess = events[0].payload as MqttPublishMessage;
          final topic = events[0].topic;
          final payload = MqttPublishPayload.bytesToStringAsString(
            recMess.payload.message,
          );

          _handleIncomingMessage(topic, payload);
        });

        _client!.subscribe(MqttConfig.topicAll, MqttQos.atMostOnce);

        if (mounted) {
          setState(() {
            _connectionInfo = 'Terhubung ke ${MqttConfig.brokerLabel}';
          });
        }
      } else {
        client.disconnect();
        if (mounted) {
          setState(() {
            _connected = false;
            _connectionInfo =
                'Gagal konek. State: ${status?.state}, code: ${status?.returnCode}';
          });
        }
      }
    } catch (e) {
      client.disconnect();
      if (mounted) {
        setState(() {
          _connected = false;
          _connectionInfo = 'MQTT error: $e';
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _connecting = false;
        });
      }
    }
  }

  void _onConnected() {
    if (!mounted) return;
    setState(() {
      _connected = true;
      _connectionInfo = 'MQTT Connected';
    });
  }

  void _onDisconnected() {
    if (!mounted) return;
    setState(() {
      _connected = false;
      _connectionInfo = 'MQTT Disconnected';
    });
  }

  void _onSubscribed(String topic) {
    debugPrint('Subscribed ke $topic');
  }

  void _onAutoReconnect() {
    if (!mounted) return;
    setState(() {
      _connectionInfo = 'Auto reconnect...';
    });
  }

  void _onAutoReconnected() {
    if (!mounted) return;
    setState(() {
      _connectionInfo = 'Auto reconnected';
    });
  }

  void _onPong() {
    debugPrint('Ping response diterima');
  }

  void _handleIncomingMessage(String topic, String payload) {
    try {
      debugPrint('MQTT masuk [$topic] $payload');

      final decoded = jsonDecode(payload);
      if (decoded is! Map) return;

      final data = Map<String, dynamic>.from(decoded);

      if (!mounted) return;

      setState(() {
        if (topic == MqttConfig.topicData) {
          if (data['temperature'] != null) {
            _temperature = (data['temperature'] as num).toDouble();
          }
          if (data['humidity'] != null) {
            _humidity = (data['humidity'] as num).toDouble();
          }
        }

        if (topic == MqttConfig.topicStatus) {
          if (data['mode'] != null) _mode = data['mode'].toString();
          if (data['led1'] != null) _led1 = _toBool(data['led1']);
          if (data['led2'] != null) _led2 = _toBool(data['led2']);
          if (data['servo'] != null) _servo = _toBool(data['servo']);
          if (data['servo_angle'] != null) {
            _servoAngle = (data['servo_angle'] as num).toInt();
          }
          if (data['batas_suhu'] != null) {
            _batasSuhu = (data['batas_suhu'] as num).toInt();
          }
          if (data['batas_kelembapan'] != null) {
            _batasKelembapan = (data['batas_kelembapan'] as num).toInt();
          }
          if (data['temperature'] != null) {
            _temperature = (data['temperature'] as num).toDouble();
          }
          if (data['humidity'] != null) {
            _humidity = (data['humidity'] as num).toDouble();
          }
        }

        _lastTopic = topic;
        _lastMessage = payload;
        _lastUpdate = TimeOfDay.now().format(context);
      });
    } catch (e) {
      debugPrint('Gagal parse payload: $e');
    }
  }

  void _publishCommand(Map<String, dynamic> data) {
    if (_client == null || !_connected) return;

    debugPrint('MQTT kirim [${MqttConfig.topicCommand}] ${jsonEncode(data)}');

    final builder = MqttClientPayloadBuilder();
    builder.addString(jsonEncode(data));

    _client!.publishMessage(
      MqttConfig.topicCommand,
      MqttQos.atLeastOnce,
      builder.payload!,
    );
  }

  void _setAutoMode() {
    setState(() {
      _mode = 'auto';
    });

    _publishCommand({'mode': 'auto'});
  }

  void _setManualMode() {
    setState(() {
      _mode = 'manual';
    });

    _publishCommand({
      'mode': 'manual',
      'led1': _led1,
      'led2': _led2,
      'servo': _servo,
    });
  }

  void _sendOutputState() {
    _publishCommand({
      'mode': 'manual',
      'led1': _led1,
      'led2': _led2,
      'servo': _servo,
    });
  }

  Widget _buildTopHeader() {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF0F766E), Color(0xFF14B8A6)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: Colors.teal.withOpacity(0.25),
            blurRadius: 18,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'DHT22 Smart Control',
            style: TextStyle(
              color: Colors.white,
              fontSize: 24,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Monitoring suhu, kelembapan, LED, dan aktuator servo via MQTT',
            style: TextStyle(
              color: Colors.white.withOpacity(0.92),
              fontSize: 14,
            ),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _buildStatusChip(
                icon: _connected ? Icons.cloud_done : Icons.cloud_off,
                label: _connected ? 'MQTT Connected' : 'MQTT Disconnected',
                color: _connected ? Colors.green : Colors.redAccent,
              ),
              _buildStatusChip(
                icon: _mode == 'auto' ? Icons.auto_mode : Icons.touch_app,
                label: _mode.toUpperCase(),
                color: _mode == 'auto' ? Colors.orange : Colors.blue,
              ),
              _buildStatusChip(
                icon: kIsWeb ? Icons.language : Icons.phone_android,
                label: kIsWeb ? 'WEB' : 'ANDROID/NATIVE',
                color: Colors.white,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStatusChip({
    required IconData icon,
    required String label,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.18),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: Colors.white.withOpacity(0.20)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: color, size: 18),
          const SizedBox(width: 8),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSensorCard() {
    return _glassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Data Sensor',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _metricTile(
                  icon: Icons.thermostat,
                  title: 'Suhu',
                  value: '${_temperature.toStringAsFixed(1)} °C',
                  color: Colors.orange,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _metricTile(
                  icon: Icons.water_drop,
                  title: 'Kelembapan',
                  value: '${_humidity.toStringAsFixed(1)} %',
                  color: Colors.blue,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _metricTile({
    required IconData icon,
    required String title,
    required String value,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: color.withOpacity(0.08),
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        children: [
          Icon(icon, size: 34, color: color),
          const SizedBox(height: 10),
          Text(
            title,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Text(
            value,
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
          ),
        ],
      ),
    );
  }

  Widget _buildModeCard() {
    return _glassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Mode Kontrol',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: _connected ? _setAutoMode : null,
                  icon: const Icon(Icons.auto_mode),
                  label: const Text('AUTO'),
                  style: FilledButton.styleFrom(
                    backgroundColor: _mode == 'auto'
                        ? Colors.teal
                        : Colors.grey.shade400,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton.icon(
                  onPressed: _connected ? _setManualMode : null,
                  icon: const Icon(Icons.tune),
                  label: const Text('MANUAL'),
                  style: FilledButton.styleFrom(
                    backgroundColor: _mode == 'manual'
                        ? Colors.indigo
                        : Colors.grey.shade400,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            _mode == 'auto'
                ? 'Mode AUTO: LED dan servo dikendalikan dari nilai suhu/kelembapan.'
                : 'Mode MANUAL: kontrol output langsung dari aplikasi.',
            style: TextStyle(color: Colors.grey.shade700, height: 1.4),
          ),
        ],
      ),
    );
  }

  Widget _buildControlCard() {
    final controlEnabled = _connected;

    return _glassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Kontrol Output',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 14),
          _switchTile(
            title: 'LED Suhu',
            subtitle: 'GPIO 18',
            icon: Icons.lightbulb,
            value: _led1,
            enabled: controlEnabled,
            onChanged: (val) {
              setState(() {
                _mode = 'manual';
                _led1 = val;
              });
              _sendOutputState();
            },
          ),
          const SizedBox(height: 10),
          _switchTile(
            title: 'LED Kelembapan',
            subtitle: 'GPIO 5',
            icon: Icons.lightbulb_circle,
            value: _led2,
            enabled: controlEnabled,
            onChanged: (val) {
              setState(() {
                _mode = 'manual';
                _led2 = val;
              });
              _sendOutputState();
            },
          ),
          const SizedBox(height: 10),
          _switchTile(
            title: 'Aktuator Servo',
            subtitle: 'GPIO 19',
            icon: Icons.settings_remote,
            value: _servo,
            enabled: controlEnabled,
            onChanged: (val) {
              setState(() {
                _mode = 'manual';
                _servo = val;
              });
              _sendOutputState();
            },
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.black.withOpacity(0.04),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(
              children: [
                const Icon(Icons.rotate_right, color: Colors.teal),
                const SizedBox(width: 10),
                Text(
                  'Sudut servo saat ini: $_servoAngle°',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _switchTile({
    required String title,
    required String subtitle,
    required IconData icon,
    required bool value,
    required bool enabled,
    required ValueChanged<bool> onChanged,
  }) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      decoration: BoxDecoration(
        color: enabled
            ? (value ? Colors.teal.withOpacity(0.10) : Colors.white)
            : Colors.grey.withOpacity(0.10),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: value ? Colors.teal : Colors.grey.withOpacity(0.25),
        ),
      ),
      child: Row(
        children: [
          CircleAvatar(
            backgroundColor: value ? Colors.teal : Colors.grey.shade300,
            child: Icon(icon, color: value ? Colors.white : Colors.black54),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                title,
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              subtitle: Text(subtitle),
            ),
          ),
          Switch(value: value, onChanged: enabled ? onChanged : null),
        ],
      ),
    );
  }

  Widget _buildInfoCard() {
    return _glassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Info Sistem',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 14),
          _infoRow('Platform', kIsWeb ? 'Web / Browser' : 'Android / Native'),
          _infoRow('Broker', MqttConfig.brokerLabel),
          _infoRow('Status koneksi', _connectionInfo),
          _infoRow('Topic data', MqttConfig.topicData),
          _infoRow('Topic status', MqttConfig.topicStatus),
          _infoRow('Topic command', MqttConfig.topicCommand),
          _infoRow('Topic diterima', _lastTopic),
          _infoRow('Batas suhu', '$_batasSuhu °C'),
          _infoRow('Batas kelembapan', '$_batasKelembapan %'),
          _infoRow('Last update', _lastUpdate),
          const SizedBox(height: 10),
          Text(
            'Payload terakhir:\n$_lastMessage',
            style: const TextStyle(height: 1.5),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _connecting ? null : _connectMqtt,
              icon: const Icon(Icons.refresh),
              label: Text(_connecting ? 'Menghubungkan...' : 'Reconnect MQTT'),
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 16),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _infoRow(String title, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 130,
            child: Text(
              title,
              style: TextStyle(
                color: Colors.grey.shade700,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  Widget _glassCard({required Widget child}) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.06),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _connectMqtt,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                _buildTopHeader(),
                const SizedBox(height: 16),
                _buildSensorCard(),
                _buildModeCard(),
                _buildControlCard(),
                _buildInfoCard(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

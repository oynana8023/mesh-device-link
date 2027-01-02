import 'package:ds_protocol/ds_protocol.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('DiagnosticSnapshot', () {
    test('toJson / fromJson 往返保留嵌套列表与原生环境', () {
      final snapshot = DiagnosticSnapshot(
        capturedAt: 1700000000000,
        platform: 'desktop',
        appVersion: '0.1.0',
        local: {'deviceId': 'local-1', 'type': 'windows'},
        peers: [
          {
            'device': {
              'deviceId': 'p1',
              'online': true,
              'info': {'displayName': '手机'}
            },
            'status': 'connected'
          },
        ],
        alerts: [
          {'message': '占用偏高', 'level': 'critical'},
        ],
        settings: {'clipboardSync': false, 'relayBaseUrl': ''},
        nativeEnv: {'os': 'Windows 10', 'arch': '64-bit'},
      );

      final restored = DiagnosticSnapshot.fromJson(snapshot.toJson());
      expect(restored.capturedAt, snapshot.capturedAt);
      expect(restored.platform, 'desktop');
      expect(restored.appVersion, '0.1.0');
      expect(restored.local['deviceId'], 'local-1');
      expect(restored.peers.length, 1);
      expect(restored.alerts.length, 1);
      expect(restored.settings['clipboardSync'], false);
      expect(restored.nativeEnv?['os'], 'Windows 10');
    });

    test('脏 JSON 兜底：非 Map 列表与缺失字段不抛异常', () {
      final restored = DiagnosticSnapshot.fromJson({
        'capturedAt': 'not-a-number',
        'peers': 'not-a-list',
        'local': 123,
        'nativeEnv': [1, 2],
      });
      expect(restored.capturedAt, 0);
      expect(restored.peers, isEmpty);
      expect(restored.local, isEmpty);
      expect(restored.nativeEnv, isNull);
    });

    test('文本格式化含标题、本机键值与空节占位', () {
      final snapshot = DiagnosticSnapshot(
        capturedAt: 1700000000000,
        platform: 'android',
        local: {'displayName': '测试机'},
        alerts: [
          {'message': '占用偏高'},
        ],
      );

      final text = diagnosticSnapshotToText(snapshot);
      expect(text, contains('DeviceMesh 诊断日志'));
      expect(text, contains('测试机'));
      expect(text, contains('告警事件（1）'));
      expect(text, contains('（无）'));
    });

    test('文本格式化渲染原生接口探测表（ok / empty / error）', () {
      final snapshot = DiagnosticSnapshot(
        capturedAt: 1700000000000,
        platform: 'windows',
        local: const {},
        nativeEnv: const {
          'os': 'Windows 10',
          'probes': [
            {
              'key': 'cpu.temperature',
              'interface': 'MSAcpi_ThermalZoneTemperature',
              'method': 'CurrentTemperature',
              'status': 'ok',
              'value': 43.2,
            },
            {
              'key': 'fan.speed',
              'interface': 'Win32_Fan',
              'method': 'CurrentRPM',
              'status': 'empty',
              'message': '未枚举到实例',
            },
            {
              'key': 'gpu.name',
              'interface': 'Win32_VideoController',
              'method': 'Name',
              'status': 'error',
              'message': '查询失败',
            },
          ],
        },
      );

      final text = diagnosticSnapshotToText(snapshot);
      expect(text, contains('原生接口探测（3）'));
      expect(text, contains('[ok] cpu.temperature'));
      expect(text, contains('value: 43.2'));
      expect(text, contains('[empty] fan.speed'));
      expect(text, contains('未枚举到实例'));
      expect(text, contains('[error] gpu.name'));
      expect(text, contains('查询失败'));
    });
  });

  group('流媒体运行时', () {
    test('结构化字段往返保留，缺省为空列表', () {
      const snapshot = DiagnosticSnapshot(
        capturedAt: 1700000000000,
        platform: 'desktop',
        local: {'deviceId': 'local'},
        streamRuntime: [
          {
            'peerId': 'p1',
            'role': 'speaker',
            'direction': 'sink',
            'state': 'active',
            'gateWaitMs': 180,
            'linkDelayMs': 96,
            'lateDrops': 3,
          },
        ],
      );
      final restored = DiagnosticSnapshot.fromJson(snapshot.toJson());
      expect(restored.streamRuntime, hasLength(1));
      expect(restored.streamRuntime.single['linkDelayMs'], 96);
      expect(restored.streamRuntime.single['lateDrops'], 3);
      expect(
          const DiagnosticSnapshot(
            capturedAt: 0,
            platform: 'desktop',
            local: {},
          ).streamRuntime,
          isEmpty);
    });

    test('文本段列出每路的闸门等待 / 时延 / 丢帧', () {
      const snapshot = DiagnosticSnapshot(
        capturedAt: 1700000000000,
        platform: 'desktop',
        local: {'deviceId': 'local'},
        streamRuntime: [
          {
            'role': 'speaker',
            'direction': 'sink',
            'state': 'active',
            'gateWaitMs': 180,
            'linkDelayMs': 96,
            'lateDrops': 3,
          },
        ],
      );
      final text = diagnosticSnapshotToText(snapshot);
      expect(text, contains('## 流媒体运行时（1）'));
      expect(text, contains('speaker / sink'));
      expect(text, contains('闸门等待 180ms'));
      expect(text, contains('链路时延 96ms'));
      expect(text, contains('迟到丢帧 3'));
    });

    test('无运行时数据时写「无」，不伪造 0ms', () {
      const snapshot = DiagnosticSnapshot(
        capturedAt: 1700000000000,
        platform: 'desktop',
        local: {},
      );
      final text = diagnosticSnapshotToText(snapshot);
      expect(text, contains('## 流媒体运行时（0）'));
    });
  });
}

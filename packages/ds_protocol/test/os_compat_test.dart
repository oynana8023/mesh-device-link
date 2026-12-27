import 'package:ds_protocol/ds_protocol.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('windowsMarketingName', () {
    test('按 BuildNumber 分界识别 Win7/8/8.1/10/11', () {
      expect(windowsMarketingName(7600), 'Windows 7');
      expect(windowsMarketingName(7601), 'Windows 7');
      expect(windowsMarketingName(9200), 'Windows 8');
      expect(windowsMarketingName(9600), 'Windows 8.1');
      expect(windowsMarketingName(10240), 'Windows 10');
      expect(windowsMarketingName(19045), 'Windows 10');
      expect(windowsMarketingName(21999), 'Windows 10');
      expect(windowsMarketingName(22000), 'Windows 11');
      expect(windowsMarketingName(22621), 'Windows 11');
      expect(windowsMarketingName(26100), 'Windows 11');
    });

    test('缺失或更老版本返回空串，不猜测', () {
      expect(windowsMarketingName(null), '');
      expect(windowsMarketingName(2600), '');
      expect(windowsMarketingName(7000), '');
    });
  });

  group('cpuVendorFromModel', () {
    test('从型号名提取 Intel / AMD / Qualcomm', () {
      expect(
        cpuVendorFromModel('Intel(R) Xeon(R) E3-1241 v3 @ 3.50GHz'),
        'Intel',
      );
      expect(
        cpuVendorFromModel('AMD Ryzen 5 5600X 6-Core Processor'),
        'AMD',
      );
      expect(
        cpuVendorFromModel('Qualcomm Snapdragon 8cx Gen 3'),
        'Qualcomm',
      );
    });

    test('识别不出返回空串', () {
      expect(cpuVendorFromModel(''), '');
      expect(cpuVendorFromModel('Unknown Processor'), '');
    });
  });

  group('gpuVendorFromModel', () {
    test('从显卡名提取 NVIDIA / AMD / Intel / Qualcomm', () {
      expect(gpuVendorFromModel('NVIDIA GeForce RTX 3060'), 'NVIDIA');
      expect(gpuVendorFromModel('GeForce GTX 1660'), 'NVIDIA');
      expect(gpuVendorFromModel('Radeon RX 580'), 'AMD');
      expect(gpuVendorFromModel('Intel(R) UHD Graphics 730'), 'Intel');
      expect(gpuVendorFromModel('Qualcomm Adreno 730'), 'Qualcomm');
    });

    test('识别不出返回空串', () {
      expect(gpuVendorFromModel(''), '');
      expect(gpuVendorFromModel('Unknown Display'), '');
    });
  });
}

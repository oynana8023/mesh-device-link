import 'dart:io';
import 'dart:typed_data';

import 'package:ds_control/ds_control.dart';

/// 续传校验用的采样窗口：头 256 KiB + 尾 256 KiB。
///
/// 不整文件哈希是有意的：3 GiB 的文件在每次「继续发」时全量读一遍会白等几十秒，
/// 而两端只要都按同一个窗口采样，就能识破「同名同长但内容不是同一个文件」这种
/// 最常见的误续传。
const int prefixCrcWindow = 256 * 1024;

/// 计算文件前 [length] 个字节的采样 CRC32（头尾各 [prefixCrcWindow] 字节）。
///
/// [length] <= 0 返回 0，表示「没有已收字节，不需要校验」。
Future<int> prefixCrc32(File file, int length) async {
  if (length <= 0) return 0;
  final raf = await file.open();
  try {
    final total = await raf.length();
    final usable = length > total ? total : length;
    final headLength = usable < prefixCrcWindow ? usable : prefixCrcWindow;
    await raf.setPosition(0);
    final head = await raf.read(headLength);
    if (usable <= headLength) return crc32Of(head);

    // 尾巴：贴着 length 结尾的最后窗口长度，避免大文件全量读。
    final tailLength = usable - headLength < prefixCrcWindow
        ? usable - headLength
        : prefixCrcWindow;
    await raf.setPosition(usable - tailLength);
    final tail = await raf.read(tailLength);
    return crc32Of(Uint8List.fromList([...head, ...tail]));
  } finally {
    await raf.close();
  }
}

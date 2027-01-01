package com.devicemesh.mobile

import android.graphics.ImageFormat
import android.graphics.Rect
import android.graphics.YuvImage
import android.media.Image
import android.media.ImageReader
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaCodecList
import android.media.MediaFormat
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.util.Log
import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer

/**
 * 入站 H.264 解码：Annex-B 码流进，JPEG 出。
 *
 * 为什么解码完还要再压成 JPEG：Dart 侧的渲染路径是 `Image.memory`，它只认图片
 * 格式。把 H.264 解成画面后重压一张 JPEG（质量 70、尺寸本来就小），渲染层就
 * 完全不用改，也不必注册 Flutter Texture 走原生纹理桥。
 *
 * 只做最保守的配置：硬解 `video/avc`，输出到 ImageReader 的 YUV_420_888 表面，
 * 再把 YUV 拼成 NV21 交给系统 YuvImage 压 JPEG。任一步失败都如实返回 null，
 * 由 Dart 侧按失败计数决定是否放弃这条 H.264 链路。
 */
class H264FrameDecoder {
  companion object {
    private const val TAG = "MeshH264Decoder"
    private const val JPEG_QUALITY = 70
  }

  private var codec: MediaCodec? = null
  private var imageReader: ImageReader? = null
  private var handlerThread: HandlerThread? = null
  private var width = 0
  private var height = 0
  private var started = false
  private var lastJpeg: ByteArray? = null
  private val bufferInfo = MediaCodec.BufferInfo()

  /** 本机是否有可用的 H.264 解码器（能力探测用，不做真正解码）。 */
  fun isAvailable(): Boolean = try {
    val list = MediaCodecList(MediaCodecList.REGULAR_CODECS)
    list.codecInfos.any { info ->
      !info.isEncoder &&
        info.supportedTypes.any { it.equals(MediaFormat.MIMETYPE_VIDEO_AVC, true) }
    }
  } catch (e: Exception) {
    Log.w(TAG, "枚举解码器失败", e)
    false
  }

  /** 喂一帧 Annex-B 数据，返回本次新解出的 JPEG；没有新画面时返回 null。 */
  @Synchronized
  fun decode(annexb: ByteArray): ByteArray? {
    if (annexb.isEmpty()) return null
    if (!started && !start(annexb)) return null
    val active = codec ?: return null
    lastJpeg = null

    try {
      val inputIndex = active.dequeueInputBuffer(2_000)
      if (inputIndex >= 0) {
        val buffer = active.getInputBuffer(inputIndex)
        if (buffer != null) {
          buffer.clear()
          // 单帧可能超过输入缓冲（关键帧常见）：放满即可，解码器会自己等后续
          // 数据补齐，真丢了同步就靠下一个 IDR 恢复。
          val length = if (annexb.size <= buffer.capacity()) annexb.size else buffer.capacity()
          buffer.put(annexb, 0, length)
          active.queueInputBuffer(inputIndex, 0, length, 0, 0)
        }
      }
    } catch (e: Exception) {
      Log.w(TAG, "喂入解码数据失败", e)
      release()
      return null
    }

    try {
      while (true) {
        val outIndex = active.dequeueOutputBuffer(bufferInfo, 0)
        if (outIndex == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
          // 分辨率以解码器实际输出为准（SPS 里的可能带裁剪信息）。
          val format = active.outputFormat
          val w = format.getInteger(MediaFormat.KEY_WIDTH)
          val h = format.getInteger(MediaFormat.KEY_HEIGHT)
          if (w > 0 && h > 0) {
            width = w
            height = h
          }
          continue
        }
        if (outIndex < 0) break
        // 渲染到 surface：画面在 ImageReader 的回调里取。
        active.releaseOutputBuffer(outIndex, true)
      }
    } catch (e: Exception) {
      Log.w(TAG, "取解码输出失败", e)
      release()
      return null
    }

    // 画面异步到达：等一小会（最多约 60ms）拿最新一张，超过就当这帧还没出来。
    var waited = 0
    while (lastJpeg == null && waited < 30) {
      try {
        Thread.sleep(2)
      } catch (_: InterruptedException) {
        break
      }
      waited++
    }
    return lastJpeg
  }

  /** 首帧到达时用码流里的 SPS/PPS 建解码器。 */
  private fun start(annexb: ByteArray): Boolean {
    val params = H264ParameterSets.extract(annexb) ?: return false
    val w = params.width
    val h = params.height
    if (w <= 0 || h <= 0) return false
    try {
      val format = MediaFormat.createVideoFormat(MediaFormat.MIMETYPE_VIDEO_AVC, w, h)
      // csd-0 = SPS（含起始码），csd-1 = PPS；解码器靠它定 profile / level。
      format.setByteBuffer("csd-0", ByteBuffer.wrap(params.sps))
      format.setByteBuffer("csd-1", ByteBuffer.wrap(params.pps))
      if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
        // 实时优先：解码迟到的帧对投屏没用，宁可丢也不排长队。
        format.setInteger(MediaFormat.KEY_PRIORITY, 1)
      }

      val thread = HandlerThread("mesh-h264")
      thread.start()
      val callbackHandler = Handler(thread.looper)
      val reader = ImageReader.newInstance(w, h, ImageFormat.YUV_420_888, 3)
      reader.setOnImageAvailableListener({ r -> handleImage(r) }, callbackHandler)

      val decoder = MediaCodec.createDecoderByType(MediaFormat.MIMETYPE_VIDEO_AVC)
      decoder.configure(format, reader.surface, null, 0)
      decoder.start()

      handlerThread = thread
      imageReader = reader
      codec = decoder
      width = w
      height = h
      started = true
      return true
    } catch (e: Exception) {
      Log.w(TAG, "建立 H.264 解码器失败", e)
      release()
      return false
    }
  }

  /** ImageReader 回调：YUV_420_888 → NV21 → JPEG。 */
  private fun handleImage(reader: ImageReader) {
    val image: Image? = try {
      reader.acquireLatestImage()
    } catch (e: Exception) {
      Log.w(TAG, "取解码画面失败", e)
      null
    }
    if (image == null) return
    try {
      val jpeg = yuv420ToJpeg(image)
      if (jpeg != null && jpeg.isNotEmpty()) lastJpeg = jpeg
    } catch (e: Exception) {
      Log.w(TAG, "YUV 转 JPEG 失败", e)
    } finally {
      image.close()
    }
  }

  private fun yuv420ToJpeg(image: Image): ByteArray? {
    val iw = image.width
    val ih = image.height
    if (iw <= 0 || ih <= 0) return null
    val yPlane = image.planes[0]
    val uPlane = image.planes[1]
    val vPlane = image.planes[2]
    val yBuffer: ByteBuffer = yPlane.buffer
    val uBuffer: ByteBuffer = uPlane.buffer
    val vBuffer: ByteBuffer = vPlane.buffer
    val yRowStride = yPlane.rowStride
    val yPixelStride = yPlane.pixelStride
    val uRowStride = uPlane.rowStride
    val uPixelStride = uPlane.pixelStride
    val vRowStride = vPlane.rowStride
    val vPixelStride = vPlane.pixelStride

    // NV21 = 全量 Y + (V,U) 交错。先逐行拷 Y（按像素步长处理对齐），
    // 再按 2×2 取一次亮度/色度（色度平面宽高各是 Y 的一半）。
    val ySize = iw * ih
    val nv21 = ByteArray(ySize + ySize / 2)
    var pos = 0
    var row = 0
    while (row < ih) {
      val base = row * yRowStride
      var col = 0
      while (col < iw) {
        nv21[pos++] = yBuffer.get(base + col * yPixelStride)
        col++
      }
      row++
    }
    pos = ySize
    row = 0
    while (row < ih / 2) {
      var col = 0
      while (col < iw / 2) {
        val u = uBuffer.get(row * uRowStride + col * uPixelStride)
        val v = vBuffer.get(row * vRowStride + col * vPixelStride)
        nv21[pos++] = v
        nv21[pos++] = u
        col++
      }
      row++
    }

    val yuv = YuvImage(nv21, ImageFormat.NV21, iw, ih, null)
    val out = ByteArrayOutputStream()
    val rect = Rect(0, 0, iw, ih)
    return if (yuv.compressToJpeg(rect, JPEG_QUALITY, out)) out.toByteArray() else null
  }

  @Synchronized
  fun release() {
    started = false
    try {
      codec?.stop()
    } catch (_: Exception) {
    }
    try {
      codec?.release()
    } catch (_: Exception) {
    }
    codec = null
    try {
      imageReader?.close()
    } catch (_: Exception) {
    }
    imageReader = null
    try {
      handlerThread?.quitSafely()
    } catch (_: Exception) {
    }
    handlerThread = null
    lastJpeg = null
    width = 0
    height = 0
  }
}

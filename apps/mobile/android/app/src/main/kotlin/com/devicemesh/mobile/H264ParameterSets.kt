package com.devicemesh.mobile

/**
 * 从 Annex-B 码流里抠出 SPS / PPS，并解析出画面尺寸。
 *
 * 为什么要自己解析：MediaCodec 建解码器必须给宽高，而宽高只存在于 SPS 里。
 * 只解到「宽高」为止，不碰 VUI，尽量少写易错代码；解不出来就返回 null，
 * 上层按失败处理（下次关键帧再试）。
 */
object H264ParameterSets {

  /** SPS / PPS 原始字节（含 4 字节起始码）与解析出的宽高。 */
  class Params(
    val sps: ByteArray,
    val pps: ByteArray,
    val width: Int,
    val height: Int,
  )

  fun extract(annexb: ByteArray): Params? {
    var sps: ByteArray? = null
    var pps: ByteArray? = null
    var offset = 0
    val size = annexb.size
    while (offset + 3 < size) {
      var start = -1
      var header = 0
      var i = offset
      while (i + 3 < size) {
        if (annexb[i] == 0.toByte() && annexb[i + 1] == 0.toByte()) {
          if (annexb[i + 2] == 1.toByte()) {
            start = i
            header = i + 3
            break
          }
          if (annexb[i + 2] == 0.toByte() && annexb[i + 3] == 1.toByte()) {
            start = i
            header = i + 4
            break
          }
        }
        i++
      }
      if (start < 0) break
      val type = annexb[header].toInt() and 0x1F
      // 找下一个起始码作为本 NAL 的结束位置。
      var next = header + 1
      var end = size
      while (next + 3 < size) {
        if (annexb[next] == 0.toByte() && annexb[next + 1] == 0.toByte() &&
          (annexb[next + 2] == 1.toByte() ||
            (annexb[next + 2] == 0.toByte() && annexb[next + 3] == 1.toByte()))
        ) {
          end = next
          break
        }
        next++
      }
      if (type == 7 && sps == null) {
        sps = annexb.copyOfRange(start, end)
      } else if (type == 8 && pps == null) {
        pps = annexb.copyOfRange(start, end)
      }
      offset = if (end >= size) size else end
      if (sps != null && pps != null) break
    }
    val s = sps ?: return null
    val p = pps ?: return null
    val dimensions = parseSps(s) ?: return null
    return Params(sps = s, pps = p, width = dimensions[0], height = dimensions[1])
  }

  /** 去掉防竞争字节（00 00 03 → 00 00），再按位读。 */
  private fun stripEmulationPrevention(nal: ByteArray): ByteArray {
    val out = ByteArray(nal.size)
    var len = 0
    var zeros = 0
    for (b in nal) {
      if (zeros >= 2 && b == 3.toByte()) {
        zeros = 0
        continue
      }
      out[len++] = b
      zeros = if (b == 0.toByte()) zeros + 1 else 0
    }
    return out.copyOf(len)
  }

  private class BitReader(private val data: ByteArray, private var bitPos: Int) {
    fun u1(): Int {
      val byteIndex = bitPos ushr 3
      if (byteIndex >= data.size) throw IllegalStateException("SPS 越界")
      val bit = (data[byteIndex].toInt() ushr (7 - (bitPos and 7))) and 1
      bitPos++
      return bit
    }

    fun u(count: Int): Int {
      var value = 0
      repeat(count) { value = (value shl 1) or u1() }
      return value
    }

    /** 无符号指数哥伦布。 */
    fun ue(): Int {
      var leadingZeros = 0
      while (u1() == 0) {
        leadingZeros++
        if (leadingZeros > 31) throw IllegalStateException("SPS 指数哥伦布过长")
      }
      if (leadingZeros == 0) return 0
      return ((1 shl leadingZeros) - 1) + u(leadingZeros)
    }

    /** 有符号指数哥伦布（这里只用来跳过字段，不关心数值）。 */
    fun se(): Int {
      val value = ue()
      return if (value % 2 == 1) (value + 1) / 2 else -(value / 2)
    }
  }

  /** 解析 SPS 的宽高（含裁剪）。失败返回 null。 */
  private fun parseSps(nalWithStartCode: ByteArray): IntArray? {
    // 跳过起始码与 1 字节 NAL 头（type 7）。
    var payloadStart = 0
    if (nalWithStartCode.size > 4 && nalWithStartCode[2] == 1.toByte()) {
      payloadStart = 4
    } else if (nalWithStartCode.size > 5 && nalWithStartCode[3] == 1.toByte()) {
      payloadStart = 5
    } else {
      return null
    }
    if (payloadStart >= nalWithStartCode.size) return null
    val body = nalWithStartCode.copyOfRange(payloadStart, nalWithStartCode.size)
    val rbsp = stripEmulationPrevention(body)
    if (rbsp.size < 4) return null
    return try {
      val reader = BitReader(rbsp, 0)
      val profileIdc = reader.u(8)
      reader.u(8) // 约束标志 + 保留位
      reader.u(8) // level_idc
      reader.ue() // seq_parameter_set_id

      var chromaFormatIdc = 1
      if (profileIdc == 100 || profileIdc == 110 || profileIdc == 122 ||
        profileIdc == 244 || profileIdc == 44 || profileIdc == 83 ||
        profileIdc == 86 || profileIdc == 118 || profileIdc == 128 ||
        profileIdc == 138 || profileIdc == 139 || profileIdc == 134 ||
        profileIdc == 135
      ) {
        chromaFormatIdc = reader.ue()
        if (chromaFormatIdc == 3) reader.u1() // separate_colour_plane_flag
        reader.ue() // bit_depth_luma_minus8
        reader.ue() // bit_depth_chroma_minus8
        reader.u1() // qpprime_y_zero_transform_bypass_flag
        if (reader.u1() == 1) { // seq_scaling_matrix_present_flag
          val count = if (chromaFormatIdc == 3) 12 else 8
          repeat(count) { index ->
            if (reader.u1() == 1) {
              // 跳过缩放矩阵：值本身是 se，按 4×4 / 8×8 的已知长度走完。
              val size = if (index < 6) 16 else 64
              var lastScale = 8
              var nextScale = 8
              repeat(size) {
                if (nextScale != 0) {
                  val delta = reader.se()
                  nextScale = (lastScale + delta + 256) % 256
                }
                if (nextScale != 0) lastScale = nextScale
              }
            }
          }
        }
      }

      reader.ue() // log2_max_frame_num_minus4
      val picOrderCntType = reader.ue()
      if (picOrderCntType == 0) {
        reader.ue() // log2_max_pic_order_cnt_lsb_minus4
      } else if (picOrderCntType == 1) {
        reader.u1() // delta_pic_order_always_zero_flag
        reader.se() // offset_for_non_ref_pic
        reader.se() // offset_for_top_to_bottom_field
        val cycle = reader.ue()
        repeat(cycle) { reader.se() }
      }
      reader.ue() // max_num_ref_frames
      reader.u1() // gaps_in_frame_num_value_allowed_flag

      val widthInMbs = reader.ue() + 1
      val heightInMapUnits = reader.ue() + 1
      val frameMbsOnly = reader.u1()
      if (frameMbsOnly == 0) reader.u1() // mb_adaptive_frame_field_flag
      reader.u1() // direct_8x8_inference_flag

      var cropLeft = 0
      var cropRight = 0
      var cropTop = 0
      var cropBottom = 0
      if (reader.u1() == 1) { // frame_cropping_flag
        cropLeft = reader.ue()
        cropRight = reader.ue()
        cropTop = reader.ue()
        cropBottom = reader.ue()
      }

      // 4:2:0 时裁剪单位是 2 个亮度像素，4:2:2 / 4:4:4 各有不同比例。
      val chromaArrayType = if (chromaFormatIdc == 3) 0 else chromaFormatIdc
      val cropUnitX: Int
      val cropUnitY: Int
      if (chromaArrayType == 1) {
        cropUnitX = 2
        cropUnitY = 2 * (2 - frameMbsOnly)
      } else if (chromaArrayType == 2) {
        cropUnitX = 2
        cropUnitY = 1 * (2 - frameMbsOnly)
      } else {
        cropUnitX = 1
        cropUnitY = 1 * (2 - frameMbsOnly)
      }

      var width = widthInMbs * 16
      var height = (2 - frameMbsOnly) * heightInMapUnits * 16
      width -= (cropLeft + cropRight) * cropUnitX
      height -= (cropTop + cropBottom) * cropUnitY
      if (width <= 0 || height <= 0) return null
      intArrayOf(width, height)
    } catch (e: Exception) {
      null
    }
  }
}

package com.expresshub.app.ui

import android.content.Context
import android.graphics.Bitmap
import android.graphics.ImageDecoder
import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts.PickVisualMedia
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import com.expresshub.app.data.MallScreenshot
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.chinese.ChineseTextRecognizerOptions
import kotlinx.coroutines.*
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException

object LocalOrderReader {
    suspend fun read(ctx: Context, uri: Uri): MallScreenshot = withContext(Dispatchers.IO) {
        require(uri.scheme == "content") { "请通过系统相册选择本机截图" }
        val source = ImageDecoder.createSource(ctx.contentResolver,uri)
        val image = ImageDecoder.decodeBitmap(source) { decoder, info, _ ->
            val edge = maxOf(info.size.width,info.size.height)
            if (edge > 4096) decoder.setTargetSampleSize((edge+4095)/4096)
            decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
        }
        recognize(image)
    }

    suspend fun recognize(image: Bitmap): MallScreenshot {
        val input = InputImage.fromBitmap(image,0)
        val lines = suspendCancellableCoroutine<List<String>> { continuation ->
            val client = TextRecognition.getClient(ChineseTextRecognizerOptions.Builder().build())
            try {
                client.process(input).addOnCompleteListener { task ->
                    client.close()
                    if (continuation.isActive) {
                        if (!task.isSuccessful) continuation.resumeWithException(IllegalStateException("无法识别这张图片"))
                        else {
                            val rows = task.result.textBlocks.flatMap { it.lines }.take(500)
                                .sortedWith(compareBy({ it.boundingBox?.centerY() ?: 0 },{ it.boundingBox?.left ?: 0 }))
                            val merged = mutableListOf<MutableList<com.google.mlkit.vision.text.Text.Line>>()
                            for (row in rows) {
                                val rect = row.boundingBox
                                val last = merged.lastOrNull()?.firstOrNull()?.boundingBox
                                if (last != null && rect != null && kotlin.math.abs(last.centerY()-rect.centerY()) <=
                                    minOf(rect.height(), last.height())*0.46) merged.last().add(row)
                                else merged.add(mutableListOf(row))
                            }
                            continuation.resume(merged.map { group ->
                                group.sortedBy { it.boundingBox?.left ?: 0 }.joinToString(" ") { it.text }
                            })
                        }
                    }
                }
            } catch (e: Exception) {
                client.close()
                continuation.resumeWithException(e)
            }
        }
        return withContext(Dispatchers.Default) { MallScreenshot.parse(lines) }
    }
}

@Composable
fun ScreenshotPicker(scanning: Boolean, busy: (Boolean) -> Unit, field: (MallScreenshot?) -> Unit) {
    val context = LocalContext.current.applicationContext
    val scope = rememberCoroutineScope()
    var message by remember { mutableStateOf("") }
    val picker = rememberLauncherForActivityResult(PickVisualMedia()) { uri ->
        if (uri != null) scope.launch {
            busy(true)
            field(null)
            message = ""
            try {
                val result = LocalOrderReader.read(context, uri)
                ensureActive()
                field(result)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                message = if (e is IllegalArgumentException && e.message?.startsWith("截图") == true ||
                    e.message?.startsWith("未读到") == true || e.message?.startsWith("订单已") == true)
                    e.message.orEmpty() else "无法读取清晰的物流信息，请换一张截图或手动填写。"
            } finally { busy(false) }
        }
    }
    Hint("在抖音商城「订单详情 → 查看物流」选择一张含运单号的截图。图片仅在本机识别，确认保存后只同步包裹字段。")
    Action(if (scanning) "正在本机识别…" else "选择订单或物流截图", Modifier.testTag("mall-select-image"), enabled=!scanning) {
        picker.launch(PickVisualMediaRequest(PickVisualMedia.ImageOnly))
    }
    if (message.isNotEmpty()) Label(message,13,Red,true)
}

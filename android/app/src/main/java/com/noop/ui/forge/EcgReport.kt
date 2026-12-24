package com.noop.ui.forge

import android.content.Context
import android.content.Intent
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.graphics.pdf.PdfDocument
import android.text.Layout
import android.text.StaticLayout
import android.text.TextPaint
import androidx.core.content.FileProvider
import com.noop.R
import com.noop.core.CoreEcg
import com.noop.ui.uiString
import java.io.File
import kotlin.math.roundToInt

/** A saved ECG as one A4 page, after iOS `EcgReportPage`: result, measurements, the strip on ECG paper, the limits. */
internal object EcgReport {
    private const val W = 595
    private const val H = 842
    private const val MARGIN = 36f

    /** The page's strip geometry: whole seconds per row over the width. */
    private const val SECONDS_PER_ROW = 6

    fun write(context: Context, detail: CoreEcg.Detail, dateTime: String): File? = runCatching {
        val doc = PdfDocument()
        val page = doc.startPage(PdfDocument.PageInfo.Builder(W, H, 1).create())
        draw(page.canvas, detail, dateTime)
        doc.finishPage(page)
        val file = File(File(context.cacheDir, "exports").apply { mkdirs() }, "NOOP-ECG-${detail.reading.startTs}.pdf")
        file.outputStream().use { doc.writeTo(it) }
        doc.close()
        file
    }.getOrNull()

    fun share(context: Context, file: File) {
        val uri = FileProvider.getUriForFile(context, "${context.packageName}.fileprovider", file)
        val send = Intent(Intent.ACTION_SEND).apply {
            type = "application/pdf"
            putExtra(Intent.EXTRA_STREAM, uri)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        context.startActivity(Intent.createChooser(send, uiString(R.string.forge_ecg_share_pdf)))
    }

    private fun text(size: Float, color: Int = Color.BLACK, bold: Boolean = false) = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
        textSize = size
        this.color = color
        isFakeBoldText = bold
    }

    private fun draw(canvas: Canvas, detail: CoreEcg.Detail, dateTime: String) {
        val r = detail.reading
        val a = detail.analysis
        canvas.drawColor(Color.WHITE)
        var y = MARGIN + 16
        canvas.drawText(uiString(R.string.forge_ecg_reading), MARGIN, y, text(20f, bold = true))
        y += 20
        canvas.drawText("NOOP Forge · WHOOP MG · $dateTime", MARGIN, y, text(10f, Color.DKGRAY))
        y += 26
        canvas.drawText(r.title, MARGIN, y, text(15f, bold = true))
        y += 22
        val values = listOf(
            uiString(R.string.forge_ecg_hr) to r.averageHr?.let { "$it bpm" },
            "RMSSD" to a?.rmssdMs?.let { "${it.roundToInt()} ms" },
            uiString(R.string.forge_ecg_pr) to a?.prMs?.let { "${it.roundToInt()} ms" },
            uiString(R.string.forge_ecg_qrs) to a?.qrsMs?.let { "${it.roundToInt()} ms" },
            uiString(R.string.forge_ecg_qt) to a?.qtMs?.let { "${it.roundToInt()} ms" },
            uiString(R.string.forge_ecg_qtc) to a?.qtcFridericiaMs?.let { "${it.roundToInt()} ms" },
        )
        val column = (W - 2 * MARGIN) / 3
        values.forEachIndexed { i, (label, value) ->
            val x = MARGIN + (i % 3) * column
            val top = y + (i / 3) * 34
            canvas.drawText(label, x, top, text(8.5f, Color.GRAY))
            canvas.drawText(value ?: "–", x, top + 14, text(12f))
        }
        y += 74
        val ppm = (W - 2 * MARGIN) / (SECONDS_PER_ROW * 25)
        val perRow = SECONDS_PER_ROW * 100
        val rows = maxOf(1, (detail.trace.size + perRow - 1) / perRow)
        val rowH = 20 * ppm
        val bottom = y + rows * rowH
        val grid = Paint(Paint.ANTI_ALIAS_FLAG).apply { strokeWidth = 0.3f }
        fun line(i: Int) = grid.apply { color = if (i % 5 == 0) Color.argb(110, 230, 80, 110) else Color.argb(50, 230, 80, 110) }
        for (i in 0..SECONDS_PER_ROW * 25) canvas.drawLine(MARGIN + i * ppm, y, MARGIN + i * ppm, bottom, line(i))
        for (i in 0..rows * 20) canvas.drawLine(MARGIN, y + i * ppm, W - MARGIN, y + i * ppm, line(i))
        val ink = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeWidth = 0.9f }
        for (row in 0 until rows) {
            val base = y + row * rowH + rowH / 2
            val path = Path()
            var pen = false
            for (i in row * perRow until minOf(detail.trace.size, (row + 1) * perRow)) {
                val s = detail.trace[i]
                if (s == null) { pen = false; continue }
                val x = MARGIN + (i - row * perRow) * ppm / 4
                val py = base - s / 1000f * 10 * ppm
                if (pen) path.lineTo(x, py) else path.moveTo(x, py)
                pen = true
            }
            canvas.drawPath(path, ink)
            canvas.drawText("${row * SECONDS_PER_ROW} s", MARGIN + 2, y + row * rowH + 8, text(6.5f, Color.GRAY))
        }
        y = bottom + 14
        listOf(R.string.forge_ecg_scale, R.string.forge_ecg_report_note).forEach {
            val layout = StaticLayout.Builder.obtain(uiString(it), 0, uiString(it).length, text(8.5f, Color.DKGRAY), (W - 2 * MARGIN).toInt())
                .setAlignment(Layout.Alignment.ALIGN_NORMAL).build()
            canvas.save()
            canvas.translate(MARGIN, y)
            layout.draw(canvas)
            canvas.restore()
            y += layout.height + 5
        }
    }
}

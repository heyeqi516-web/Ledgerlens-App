package dev.sierror.ledger

import android.content.Context
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel
import java.io.File

/** Serialize cold receipt work before the UI loads its ledger snapshot. */
internal object BackgroundPayments {
    private val handler=Handler(Looper.getMainLooper())
    private var engine: FlutterEngine?=null
    private val waiters=mutableListOf<MethodChannel.Result>()
    private var again=false
    var activities=0
        private set
    fun attached() { activities++ }
    fun detached() { activities=maxOf(0,activities-1) }
    fun barrier(reply: MethodChannel.Result) {
        if(engine==null) reply.success(null) else waiters.add(reply)
    }
    fun request(c: Context) {
        val app=c.applicationContext
        handler.post {
            if(activities>0) {
                PaymentBuffer.changed?.invoke()
                return@post
            }
            if(engine!=null) { again=true; return@post }
            if(AppGate.enabled(app)) {
                BillAlarms.posted(app,mapOf("kind" to "review","fingerprint" to "locked"))
                return@post
            }
            try {
                val worker=FlutterEngine(app)
                engine=worker
                MethodChannel(worker.dartExecutor.binaryMessenger,"dev.sierror.ledger/background")
                    .setMethodCallHandler { call,reply ->
                        try {
                            when(call.method) {
                                "directory" -> reply.success(File(app.noBackupFilesDir,"library").absolutePath)
                                "read" -> reply.success(PaymentBuffer.read(app,call.arguments as String))
                                "consume" -> { PaymentBuffer.consume(app,call.arguments as Map<*,*>);reply.success(null) }
                                "notice" -> { BillAlarms.posted(app,call.arguments as Map<*,*>);reply.success(null) }
                                "done" -> {
                                    reply.success(null)
                                    handler.post {
                                        worker.destroy()
                                        engine=null
                                        val queued=waiters.toList();waiters.clear()
                                        queued.forEach { it.success(null) }
                                        if(again) { again=false;request(app) }
                                    }
                                }
                                "backupFrame" -> reply.success(BackupKey.process(
                                    call.argument<Boolean>("seal")==true,
                                    requireNotNull(call.argument<String>("scope")),
                                    requireNotNull(call.argument<ByteArray>("data"))))
                                else -> reply.notImplemented()
                            }
                        } catch(_:Exception) { reply.error("background","后台处理未完成，记录已保留",null) }
                    }
                worker.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint(
                    io.flutter.FlutterInjector.instance().flutterLoader().findAppBundlePath(),"paymentWorker"))
            } catch(_:Exception) {
                engine?.destroy();engine=null
                val queued=waiters.toList();waiters.clear();queued.forEach { it.success(null) }
                BillAlarms.posted(app,mapOf("kind" to "review","fingerprint" to "worker-error"))
            }
        }
    }
}

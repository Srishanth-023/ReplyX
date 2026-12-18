package arm.sri.cbe

import java.util.ArrayDeque
import java.util.concurrent.Executor
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.ThreadFactory
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger

/**
 * Shared idle-expiring executor pool so receivers, dispatches, and UI MethodChannel handlers
 * do not pin separate permanent daemon threads when ReplyX is idle.
 */
object AppExecutors {

    private val threadSeq = AtomicInteger(1)
    private val uiThreadSeq = AtomicInteger(1)

    val io: ThreadPoolExecutor = ThreadPoolExecutor(
        0,
        3,
        15L,
        TimeUnit.SECONDS,
        LinkedBlockingQueue(),
        ThreadFactory { runnable ->
            Thread(runnable, "ReplyX-io-${threadSeq.getAndIncrement()}").apply {
                isDaemon = true
            }
        },
    ).apply {
        allowCoreThreadTimeOut(true)
    }

    /** Dedicated idle-expiring pool so UI MethodChannel queries never queue behind slow network/dispatch I/O. */
    val ui: ThreadPoolExecutor = ThreadPoolExecutor(
        0,
        2,
        15L,
        TimeUnit.SECONDS,
        LinkedBlockingQueue(),
        ThreadFactory { runnable ->
            Thread(runnable, "ReplyX-ui-${uiThreadSeq.getAndIncrement()}").apply {
                isDaemon = true
            }
        },
    ).apply {
        allowCoreThreadTimeOut(true)
    }

    /** Serializes tasks on top of [io] without dedicating an idle resident thread. */
    fun newSerialExecutor(): Executor = SerialExecutor(io)

    private class SerialExecutor(private val delegate: Executor) : Executor {
        private val queue = ArrayDeque<Runnable>()
        private var active: Runnable? = null

        @Synchronized
        override fun execute(command: Runnable) {
            queue.addLast {
                try {
                    command.run()
                } finally {
                    scheduleNext()
                }
            }
            if (active == null) {
                scheduleNext()
            }
        }

        @Synchronized
        private fun scheduleNext() {
            val next = queue.pollFirst()
            active = next
            if (next != null) {
                delegate.execute(next)
            }
        }
    }
}

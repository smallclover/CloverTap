package cn.agentmonitor.agent_monitor

import android.app.NotificationManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.SystemClock
import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID

internal data class CompletionTurn(val id: String, val order: Int?, val updatedAt: Long?) {
    fun toJson() = JSONObject().put("id", id).put("order", order).put("updatedAt", updatedAt)

    companion object {
        fun from(json: JSONObject) = CompletionTurn(json.getString("id"),
            if (json.has("order")) json.getInt("order") else null,
            if (json.has("updatedAt")) json.getLong("updatedAt") else null)
    }
}

private data class CompletionBatch(
    val id: String,
    val through: Long,
    val turns: List<CompletionTurn>,
    val title: String,
    val source: String,
    val postedAt: Long,
    val confirmed: Boolean,
) {
    val latest: CompletionTurn get() =
        turns.filter { it.order != null }.maxWithOrNull(compareBy({ it.order }, { it.updatedAt }))
            ?: turns.maxByOrNull { it.updatedAt ?: Long.MIN_VALUE }!!

    fun toJson() = JSONObject().put("id", id).put("through", through)
        .put("turns", JSONArray(turns.map(CompletionTurn::toJson)))
        .put("title", title).put("source", source).put("postedAt", postedAt)
        .put("confirmed", confirmed).toString()

    companion object {
        fun from(raw: String): CompletionBatch {
            val data = JSONObject(raw)
            val turns = data.getJSONArray("turns")
            return CompletionBatch(data.getString("id"), data.getLong("through"),
                List(turns.length()) { CompletionTurn.from(turns.getJSONObject(it)) },
                data.getString("title"), data.getString("source"), data.getLong("postedAt"),
                data.optBoolean("confirmed"))
        }
    }
}

/** All operations run on Android's main thread, including notification taps and swipes. */
internal class CompletionNotifications(
    private val context: Context,
    private val notices: WatchNotifications,
) {
    private val manager = context.getSystemService(NotificationManager::class.java)
    private val prefs = context.getSharedPreferences("watch_completions", Context.MODE_PRIVATE)
    private val id = WatchNotifications.COMPLETED_ID

    fun post(target: WatchTarget, title: String, source: String, turns: List<CompletionTurn>, legacyTurns: List<String>) {
        if (!notices.usable(WatchNotifications.COMPLETED)) return
        val tag = target.sessionTag(context)
        val seenKey = "seen.$tag"
        val seen = prefs.getStringSet(seenKey, emptySet()).orEmpty()
        val stored = batch(tag)
        val active = manager.activeNotifications.filter { it.id == id }
        val visible = active.any { it.tag == tag }
        val recent = stored != null && SystemClock.elapsedRealtime() - stored.postedAt in 0..1000

        val fresh = turns.associateBy { target.tag(context, target.values.take(4) + it.id) }
            .filterKeys { it !in seen }
        if (fresh.isEmpty()) {
            // A retry can finish a post interrupted between persisting and enqueuing.
            if (stored != null && !stored.confirmed) {
                publish(target, tag, stored)
            }
            return
        }
        val current = stored?.takeIf { visible || recent || !it.confirmed }
        val next = CompletionBatch(current?.id ?: UUID.randomUUID().toString(),
            (current?.through ?: 0) + fresh.size, current?.turns.orEmpty() + fresh.values, title, source,
            SystemClock.elapsedRealtime(), confirmed = false)
        // Store the event together with its receipt before calling Android. A retried
        // MethodChannel call can finish publishing it without incrementing the count.
        check(prefs.edit().putString(tag, next.toJson()).putStringSet(seenKey, seen + fresh.keys).commit())
        publish(target, tag, next)

        // 0.4.57 used turn tags. Retire known legacy cards for this session while
        // leaving their already-issued tap intents and other sessions valid.
        val legacy = active.mapNotNull { it.tag }.filterNot { it.startsWith("session.") }.toMutableSet()
        for (oldTurn in legacyTurns + turns.map(CompletionTurn::id)) {
            if (legacy.isEmpty()) break
            val oldTag = target.tag(context, target.values.take(4) + oldTurn)
            if (legacy.remove(oldTag)) manager.cancel(oldTag, id)
        }
    }

    fun consume(open: WatchOpen) {
        if (open.completion != true || open.batch == null) return
        val target = open.target
        val tag = target.sessionTag(context)
        val current = batch(tag) ?: return
        if (current.id != open.batch) return
        val remaining = current.turns.takeLast(
            (current.through - open.through).coerceIn(0, current.turns.size.toLong()).toInt())
        if (remaining.size == current.turns.size) return
        if (remaining.isEmpty()) {
            check(prefs.edit().remove(tag).commit())
            manager.cancel(tag, id)
        } else {
            // An older rendered card may be tapped while Android is updating it.
            // Consume only the events included in that particular card.
            val next = current.copy(turns = remaining, postedAt = SystemClock.elapsedRealtime(), confirmed = false)
            check(prefs.edit().putString(tag, next.toJson()).commit())
            if (notices.usable(WatchNotifications.COMPLETED)) publish(target, tag, next)
        }
    }

    private fun batch(tag: String) = prefs.getString(tag, null)?.let(CompletionBatch::from)

    private fun publish(target: WatchTarget, tag: String, batch: CompletionBatch) {
        val latest = batch.latest
        val strings = WatchLocale.resources(context)
        val count = batch.turns.size
        val summary = when {
            latest.order != null && count == 1 ->
                strings.getString(R.string.watch_completion_turn, latest.order + 1)
            latest.order != null ->
                strings.getString(R.string.watch_completion_batch, count, latest.order + 1)
            else -> strings.getQuantityString(R.plurals.watch_completion_count, count, count)
        }
        val route = WatchTarget(target.values.take(4) + latest.id)
        val open = WatchOpen(route, true, batch.id, batch.through, latest.order, count)
        val body = listOf(summary, batch.source).filter { it.isNotEmpty() }.joinToString(" · ")
        manager.notify(tag, id, notices.completed(WatchCard(route, batch.title, body, false), open))
        check(prefs.edit().putString(tag, batch.copy(confirmed = true).toJson()).commit())
    }
}

internal fun consumeCompletion(context: Context, open: WatchOpen) {
    if (open.completion != true) return
    try {
        CompletionNotifications(context, WatchNotifications(context)).consume(open)
    } catch (failure: RuntimeException) {
        // The authenticated reader route is valid even if Android cannot clear its card.
        android.util.Log.w("CloverTap", "Could not update a consumed completion notification", failure)
    }
}

class CompletionDismissed : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        WatchNotifications.fromIntent(context, intent)?.let { consumeCompletion(context, it) }
    }
}

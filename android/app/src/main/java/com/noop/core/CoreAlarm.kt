package com.noop.core

import org.json.JSONObject

/**
 * Fork (DX23876): the strap alarm that follows the phone's own alarm, as the shared core decides it (`CoreAlarm` in
 * NoopCore over `PhoneAlarmFollow`, the resolver the iPhone calls). Kotlin reads the system's next alarm and the
 * stored settings; which time wins, what happens when the phone alarm is gone and how NOOP's own alarm is left out
 * are all answered by the core. Needs no store. Analysis migration required: no.
 */
object CoreAlarm {
    /** The strap alarm to arm: its instant in epoch seconds (null when nothing buzzes) and whether it is the phone's. */
    data class Plan(val fireEpochSec: Long?, val fromPhone: Boolean)

    /** `PhoneAlarmFollow.plan`; null when the core is not in this build. */
    fun plan(enabled: Boolean, followsPhone: Boolean, phoneAlarmEpochSec: Long?, scheduleEpochSec: Long?,
             nowSec: Long = System.currentTimeMillis() / 1000): Plan? {
        val args = JSONObject().put("enabled", enabled).put("followsPhone", followsPhone).put("now", nowSec)
        phoneAlarmEpochSec?.let { args.put("phoneAlarmEpoch", it) }
        scheduleEpochSec?.let { args.put("scheduleEpoch", it) }
        val o = CoreMath.call("alarm.follow.plan", args) ?: return null
        val fire = if (o.has("fireEpoch") && !o.isNull("fireEpoch")) o.optLong("fireEpoch") else null
        return Plan(fire, o.optString("source") == "phone")
    }

    /**
     * `PhoneAlarmFollow.remember`: the phone alarm to keep after the system named [systemNextEpochSec] as its next
     * alarm ([systemNextIsOwn] when that one is NOOP's own). Null when there is none to keep, or the core is absent
     * ([available] tells the two apart).
     */
    fun remember(systemNextEpochSec: Long?, systemNextIsOwn: Boolean, rememberedSec: Long?,
                 nowSec: Long = System.currentTimeMillis() / 1000): Long? {
        val args = JSONObject().put("systemNextIsOwn", systemNextIsOwn).put("now", nowSec)
        systemNextEpochSec?.let { args.put("systemNextEpoch", it) }
        rememberedSec?.let { args.put("remembered", it) }
        val o = CoreMath.call("alarm.follow.remember", args) ?: return null
        return if (o.has("epoch") && !o.isNull("epoch")) o.optLong("epoch") else null
    }

    /** Whether the core answers at all. */
    val available: Boolean get() = CoreMath.enabled()
}

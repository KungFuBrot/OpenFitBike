package io.github.kungfubrot.openfitbike

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import io.flutter.plugin.common.EventChannel

/** Sends the phone's step count since its last start while somebody listens. */
class StepCounter(context: Context) : EventChannel.StreamHandler, SensorEventListener {
    private val manager = context.getSystemService(Context.SENSOR_SERVICE) as SensorManager
    private val sensor: Sensor? = manager.getDefaultSensor(Sensor.TYPE_STEP_COUNTER)
    private var events: EventChannel.EventSink? = null

    val available get() = sensor != null

    override fun onListen(arguments: Any?, sink: EventChannel.EventSink) {
        events = sink
        sensor?.let { manager.registerListener(this, it, SensorManager.SENSOR_DELAY_NORMAL) }
    }

    override fun onCancel(arguments: Any?) {
        manager.unregisterListener(this)
        events = null
    }

    override fun onSensorChanged(event: SensorEvent) {
        events?.success(event.values[0].toInt())
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit
}

package com.example.workout_app

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import kotlin.math.atan2
import kotlin.math.sqrt

/**
 * Magnetometer-free native Android motion plugin backing `InstrumentParallax`
 * over `EventChannel("workout_app/instrument_motion")`.
 *
 * Uses `Sensor.TYPE_GAME_ROTATION_VECTOR` (accelerometer + gyroscope fusion,
 * zero magnetometer interference near ferromagnetic gym equipment) with a
 * graceful fallback to `Sensor.TYPE_GRAVITY`.
 */
class InstrumentMotionPlugin(context: Context) : EventChannel.StreamHandler, SensorEventListener {
    companion object {
        const val CHANNEL_NAME = "workout_app/instrument_motion"

        fun registerWith(flutterEngine: FlutterEngine, context: Context) {
            val channel = EventChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL_NAME)
            channel.setStreamHandler(InstrumentMotionPlugin(context.applicationContext))
        }
    }

    private val sensorManager = context.getSystemService(Context.SENSOR_SERVICE) as? SensorManager
    private val rotationVectorSensor: Sensor? =
        sensorManager?.getDefaultSensor(Sensor.TYPE_GAME_ROTATION_VECTOR)
    private val gravitySensor: Sensor? =
        sensorManager?.getDefaultSensor(Sensor.TYPE_GRAVITY)

    private val rotationMatrix = FloatArray(9)
    private val orientationAngles = FloatArray(3)
    private var eventSink: EventChannel.EventSink? = null
    private var activeSensor: Sensor? = null

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
        startUpdates()
    }

    override fun onCancel(arguments: Any?) {
        stopUpdates()
        eventSink = null
    }

    private fun startUpdates() {
        val manager = sensorManager ?: return
        if (activeSensor != null) return
        val sensor = rotationVectorSensor ?: gravitySensor ?: return
        activeSensor = sensor
        manager.registerListener(this, sensor, SensorManager.SENSOR_DELAY_GAME)
    }

    private fun stopUpdates() {
        if (activeSensor == null) return
        sensorManager?.unregisterListener(this)
        activeSensor = null
    }

    override fun onSensorChanged(event: SensorEvent?) {
        val sink = eventSink ?: return
        if (event == null) return

        when (event.sensor.type) {
            Sensor.TYPE_GAME_ROTATION_VECTOR -> {
                SensorManager.getRotationMatrixFromVector(rotationMatrix, event.values)
                SensorManager.getOrientation(rotationMatrix, orientationAngles)
                // orientationAngles: [azimuth, pitch, roll] in radians
                val pitch = orientationAngles[1].toDouble()
                val roll = orientationAngles[2].toDouble()
                sink.success(listOf(roll, pitch))
            }

            Sensor.TYPE_GRAVITY -> {
                val gx = event.values[0].toDouble()
                val gy = event.values[1].toDouble()
                val gz = event.values[2].toDouble()
                val roll = atan2(-gx, sqrt(gy * gy + gz * gz))
                val pitch = atan2(gy, sqrt(gx * gx + gz * gz))
                sink.success(listOf(roll, pitch))
            }
        }
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {
        // No-op: tilt baseline adapts smoothly without requiring accuracy prompts.
    }
}

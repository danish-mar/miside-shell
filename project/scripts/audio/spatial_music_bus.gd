class_name SpatialMusicBus
extends RefCounted

const BUS_NAME := "Music"

var _bus_idx := -1
var _lowpass: AudioEffectLowPassFilter
var _reverb: AudioEffectReverb
var _spectrum: AudioEffectSpectrumAnalyzerInstance
var _cur_cutoff := 19000.0
var _cur_wet := 0.06
var _cur_gain_db := 0.0


func ensure_bus() -> void:
	_bus_idx = AudioServer.get_bus_index(BUS_NAME)
	if _bus_idx == -1:
		_bus_idx = AudioServer.bus_count
		AudioServer.add_bus(_bus_idx)
		AudioServer.set_bus_name(_bus_idx, BUS_NAME)
		AudioServer.set_bus_send(_bus_idx, "Master")

		_lowpass = AudioEffectLowPassFilter.new()
		_lowpass.cutoff_hz = 19000.0
		_lowpass.resonance = 0.55
		_lowpass.db = AudioEffectFilter.FILTER_12DB
		AudioServer.add_bus_effect(_bus_idx, _lowpass, 0)

		_reverb = AudioEffectReverb.new()
		_reverb.room_size = 0.42
		_reverb.damping = 0.65
		_reverb.wet = 0.06
		_reverb.dry = 0.94
		AudioServer.add_bus_effect(_bus_idx, _reverb, 1)

		var spec := AudioEffectSpectrumAnalyzer.new()
		spec.fft_size = AudioEffectSpectrumAnalyzer.FFT_SIZE_256
		spec.buffer_length = 0.12
		AudioServer.add_bus_effect(_bus_idx, spec, 2)
	else:
		_lowpass = AudioServer.get_bus_effect(_bus_idx, 0) as AudioEffectLowPassFilter
		_reverb = AudioServer.get_bus_effect(_bus_idx, 1) as AudioEffectReverb
	_spectrum = AudioServer.get_bus_effect_instance(_bus_idx, 2) as AudioEffectSpectrumAnalyzerInstance


func update_acoustics(delta: float, room: String, open_km: bool, open_mb: bool, open_bt: bool) -> void:
	if _bus_idx == -1:
		return
	var target_cutoff := 19000.0
	var target_wet := 0.06
	var target_db := 0.0

	match room:
		"main":
			target_cutoff = 19000.0
			target_wet = 0.06
			target_db = 0.0
		"kitchen":
			target_cutoff = 9200.0 if open_km else 760.0
			target_wet = 0.16 if open_km else 0.28
			target_db = -1.5 if open_km else -6.5
		"bedroom":
			target_cutoff = 9200.0 if open_mb else 720.0
			target_wet = 0.16 if open_mb else 0.28
			target_db = -1.5 if open_mb else -7.0
		"bathroom":
			var two_open := open_mb and open_bt
			target_cutoff = 3800.0 if two_open else 420.0
			target_wet = 0.30 if two_open else 0.35
			target_db = -5.5 if two_open else -11.0

	var k := 1.0 - exp(-6.5 * delta)
	_cur_cutoff = lerpf(_cur_cutoff, target_cutoff, k)
	_cur_wet = lerpf(_cur_wet, target_wet, k)
	_cur_gain_db = lerpf(_cur_gain_db, target_db, k)

	if _lowpass:
		_lowpass.cutoff_hz = _cur_cutoff
	if _reverb:
		_reverb.wet = _cur_wet
		_reverb.dry = 1.0 - _cur_wet * 0.4
	AudioServer.set_bus_volume_db(_bus_idx, _cur_gain_db)


func get_spectrum_bars(bar_count: int = 8) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(bar_count)
	if not _spectrum:
		return out
	var freqs := [60.0, 140.0, 280.0, 560.0, 1100.0, 2200.0, 4400.0, 8800.0, 14000.0]
	for i in range(bar_count):
		var f0: float = freqs[mini(i, freqs.size() - 2)]
		var f1: float = freqs[mini(i + 1, freqs.size() - 1)]
		var mag := _spectrum.get_magnitude_for_frequency_range(f0, f1).length()
		var db := linear_to_db(maxf(mag, 0.000005))
		out[i] = clampf((db + 74.0) / 42.0, 0.0, 1.0)
	return out

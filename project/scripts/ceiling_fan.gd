extends Node3D

const RPM := 15.0

func _process(delta: float) -> void:
	rotate_y(deg_to_rad(RPM * 6 * delta))

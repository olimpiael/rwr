extends Node3D

@export var move_speed: float = 3.0
@export var snap_angle_deg: float = 45.0
@export var deadzone: float = 0.25
@export var gravity: float = 9.8
@export var respawn_y_limit: float = -15.0

var webxr_interface
var can_snap_turn: bool = true
var is_aiming_teleport: bool = false
var vertical_velocity: float = 0.0
var spawn_position: Vector3

@onready var xr_origin: XROrigin3D = $XROrigin3D
@onready var xr_camera: XRCamera3D = $XROrigin3D/XRCamera3D
@onready var left_controller: XRController3D = $XROrigin3D/LeftController
@onready var right_controller: XRController3D = $XROrigin3D/RightController
@onready var teleport_ray: RayCast3D = $XROrigin3D/RightController/RayCast3D
@onready var teleport_marker: MeshInstance3D = $TeleportMarker
@onready var floor_ray: RayCast3D = $XROrigin3D/FloorRay

func _ready() -> void:
	$CanvasLayer.visible = false
	$CanvasLayer/Button.pressed.connect(self._on_button_pressed)
	teleport_marker.visible = false
	spawn_position = xr_origin.global_position

	webxr_interface = XRServer.find_interface("WebXR")
	if webxr_interface:
		webxr_interface.session_supported.connect(self._webxr_session_supported)
		webxr_interface.session_started.connect(self._webxr_session_started)
		webxr_interface.session_ended.connect(self._webxr_session_ended)
		webxr_interface.session_failed.connect(self._webxr_session_failed)
		webxr_interface.is_session_supported("immersive-vr")

func _webxr_session_supported(session_mode: String, supported: bool) -> void:
	if session_mode == 'immersive-vr':
		if supported:
			$CanvasLayer.visible = true
		else:
			OS.alert("Your browser doesn't support VR")

func _on_button_pressed() -> void:
	webxr_interface.session_mode = 'immersive-vr'
	webxr_interface.requested_reference_space_types = 'local-floor, local'
	webxr_interface.required_features = ''
	webxr_interface.optional_features = 'local-floor, hand-tracking'

	if not webxr_interface.initialize():
		OS.alert("Failed to initialize WebXR")
		return

func _webxr_session_started() -> void:
	$CanvasLayer.visible = false
	get_viewport().use_xr = true

func _webxr_session_ended() -> void:
	$CanvasLayer.visible = true
	get_viewport().use_xr = false

func _webxr_session_failed(message: String) -> void:
	OS.alert("Failed to initialize: " + message)

func _process(delta: float) -> void:
	if not get_viewport().use_xr:
		return

	_handle_smooth_locomotion(delta)
	_handle_snap_turn()
	_handle_teleportation()
	_handle_gravity(delta)

# Ruch płynny (Lewy joystick) - kierunek patrzenia, tylko płaszczyzna XZ, stała prędkość
func _handle_smooth_locomotion(delta: float) -> void:
	var left_stick: Vector2 = left_controller.get_vector2("thumbstick")
	if left_stick.length() < deadzone:
		return

	var cam_forward: Vector3 = -xr_camera.global_transform.basis.z
	cam_forward.y = 0.0
	cam_forward = cam_forward.normalized()

	var cam_right: Vector3 = xr_camera.global_transform.basis.x
	cam_right.y = 0.0
	cam_right = cam_right.normalized()

	var move_dir: Vector3 = (cam_forward * left_stick.y + cam_right * left_stick.x).normalized()
	xr_origin.global_position += move_dir * move_speed * delta

# Obrót skokowy (Prawy joystick lewo/prawo) - natychmiastowy obrót o 45 st. z blokadą
func _handle_snap_turn() -> void:
	var right_stick: Vector2 = right_controller.get_vector2("thumbstick")

	if abs(right_stick.x) > 0.7:
		if can_snap_turn:
			var turn_dir: float = -sign(right_stick.x)
			_rotate_around_head(deg_to_rad(snap_angle_deg * turn_dir))
			can_snap_turn = false
	elif abs(right_stick.x) < 0.3:
		can_snap_turn = true

func _rotate_around_head(angle_rad: float) -> void:
	var head_pos_before: Vector3 = xr_camera.global_position
	xr_origin.rotate_y(angle_rad)
	var head_pos_after: Vector3 = xr_camera.global_position
	xr_origin.global_position += (head_pos_before - head_pos_after)

# Teleportacja (Prawy joystick w przód -> celowanie na podłogę, boksy lub szczyt cylindra)
func _handle_teleportation() -> void:
	var right_stick: Vector2 = right_controller.get_vector2("thumbstick")

	if right_stick.y > 0.6:
		is_aiming_teleport = true
		teleport_ray.force_raycast_update()

		if teleport_ray.is_colliding() and teleport_ray.get_collision_normal().y > 0.7:
			var hit_point: Vector3 = teleport_ray.get_collision_point()
			teleport_marker.global_position = hit_point + Vector3(0.0, 0.01, 0.0)
			teleport_marker.visible = true
		else:
			teleport_marker.visible = false
	else:
		if is_aiming_teleport:
			if teleport_marker.visible:
				var target_point: Vector3 = teleport_marker.global_position
				var head_offset: Vector3 = xr_camera.global_position - xr_origin.global_position
				head_offset.y = 0.0
				xr_origin.global_position = target_point - head_offset
				vertical_velocity = 0.0

			teleport_marker.visible = false
			is_aiming_teleport = false

# Grawitacja i spadanie z boksów/cylindra lub poza krawędź platformy
func _handle_gravity(delta: float) -> void:
	floor_ray.global_position = xr_camera.global_position
	floor_ray.force_raycast_update()

	if floor_ray.is_colliding():
		var floor_y: float = floor_ray.get_collision_point().y
		var dist_to_floor: float = xr_origin.global_position.y - floor_y

		if dist_to_floor <= 0.05 and vertical_velocity <= 0.0:
			xr_origin.global_position.y = floor_y
			vertical_velocity = 0.0
			return

	vertical_velocity -= gravity * delta
	xr_origin.global_position.y += vertical_velocity * delta

	if xr_origin.global_position.y < respawn_y_limit:
		xr_origin.global_position = spawn_position
		vertical_velocity = 0.0

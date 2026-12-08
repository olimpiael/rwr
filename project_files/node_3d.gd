extends Node3D

@export var move_speed: float = 3.0
@export var snap_angle_deg: float = 45.0
@export var deadzone: float = 0.25

var webxr_interface
var can_snap_turn: bool = true
var is_aiming_teleport: bool = false

@onready var xr_origin: XROrigin3D = $XROrigin3D
@onready var xr_camera: XRCamera3D = $XROrigin3D/XRCamera3D
@onready var left_controller: XRController3D = $XROrigin3D/LeftController
@onready var right_controller: XRController3D = $XROrigin3D/RightController
@onready var teleport_ray: RayCast3D = $XROrigin3D/RightController/RayCast3D
@onready var teleport_marker: MeshInstance3D = $TeleportMarker

func _ready() -> void:
	$CanvasLayer.visible = false
	$CanvasLayer/Button.pressed.connect(self._on_button_pressed)
	teleport_marker.visible = false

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

# 2. Ruch płynny (Lewy joystick) - kierunek patrzenia, tylko płaszczyzna XZ, stała prędkość
func _handle_smooth_locomotion(delta: float) -> void:
	var left_stick: Vector2 = left_controller.get_vector2("thumbstick")
	if left_stick.length() < deadzone:
		return

	# Kierunek przód i prawo kamery z wyzerowaną osią Y (brak wznoszenia przy patrzeniu w górę/dół)
	var cam_forward: Vector3 = -xr_camera.global_transform.basis.z
	cam_forward.y = 0.0
	cam_forward = cam_forward.normalized()

	var cam_right: Vector3 = xr_camera.global_transform.basis.x
	cam_right.y = 0.0
	cam_right = cam_right.normalized()

	# Normalizacja wektora ruchu zapewnia stałą prędkość niezależnie od kąta wychylenia i patrzenia
	var move_dir: Vector3 = (cam_forward * left_stick.y + cam_right * left_stick.x).normalized()
	xr_origin.global_position += move_dir * move_speed * delta

# 3. Obrót skokowy (Prawy joystick lewo/prawo) - natychmiastowy obrót o 45 st. z blokadą
func _handle_snap_turn() -> void:
	var right_stick: Vector2 = right_controller.get_vector2("thumbstick")

	if abs(right_stick.x) > 0.7:
		if can_snap_turn:
			var turn_dir: float = -sign(right_stick.x)
			_rotate_around_head(deg_to_rad(snap_angle_deg * turn_dir))
			can_snap_turn = false
	elif abs(right_stick.x) < 0.3:
		# Odblokowanie dopiero po puszczeniu gałki do pozycji neutralnej
		can_snap_turn = true

func _rotate_around_head(angle_rad: float) -> void:
	var head_pos_before: Vector3 = xr_camera.global_position
	xr_origin.rotate_y(angle_rad)
	var head_pos_after: Vector3 = xr_camera.global_position
	# Korekta pozycji, aby obrót odbywał się wokół głowy gracza, a nie środka pokoju
	xr_origin.global_position += (head_pos_before - head_pos_after)

# 4. Teleportacja (Prawy joystick w przód -> celowanie, puszczenie -> skok z offsetem głowy)
func _handle_teleportation() -> void:
	var right_stick: Vector2 = right_controller.get_vector2("thumbstick")

	# Wychylenie prawej gałki w przód (w Godocie oś Y thumbsticka w przód to wartości dodatnie > 0.6)
	if right_stick.y > 0.6:
		is_aiming_teleport = true
		teleport_ray.force_raycast_update()

		if teleport_ray.is_colliding():
			var hit_point: Vector3 = teleport_ray.get_collision_point()
			teleport_marker.global_position = hit_point + Vector3(0.0, 0.01, 0.0)
			teleport_marker.visible = true
		else:
			teleport_marker.visible = false
	else:
		# Wykonaj teleportację w momencie puszczenia wychylonej wcześniej gałki
		if is_aiming_teleport:
			if teleport_marker.visible:
				var target_point: Vector3 = teleport_marker.global_position
				# Oblicz poziome przesunięcie głowy względem XROrigin3D (head offset)
				var head_offset: Vector3 = xr_camera.global_position - xr_origin.global_position
				head_offset.y = 0.0
				xr_origin.global_position = target_point - head_offset

			teleport_marker.visible = false
			is_aiming_teleport = false

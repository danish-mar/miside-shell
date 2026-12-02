extends CharacterBody3D

const MITA_GLB := preload("res://assets/mita.glb")
const MITA_CLIPS := preload("res://assets/mita_clips.glb")
const SIT_YAW_OFFSET_DEG := -32.0   # SitIdle is authored facing away from Idle; the model is turned by this while seated
const CARRY_ARM_DEG := -14.0
const OFFER_ARM_DEG := -52.0
const CARRY_ELBOW_DEG := -78.0
const OFFER_ELBOW_DEG := -28.0
const CARRY_IN_DEG := 18.0

signal chore_finished(chore_name: String, detail: String)

const EMOTES := {
	"happy": {"SmileMiddle": 0.75, "EyesSquints": 0.30},
	"excited": {"SmileBig": 0.85, "EyeBrowsUp": 0.55},
	"playful": {"Smile :3": 0.85, "Smile _3": 0.85, "TongueSmile": 0.35, "EyeBrowsUp": 0.25},
	"sad": {"EyeBrowsDown": 0.55, "AkwardSmile": 0.35, "CozyBlink": 0.35},
	"surprised": {"EyesWonder": 0.9, "EyeBrowsUp": 0.7, "O": 0.35},
	"shy": {"AkwardSmile": 0.65, "EyesSquints": 0.25, "EyeBrowsUp": 0.2},
	"annoyed": {"AnnoyMiddle": 0.7, "EyeBrowsDown": 0.6},
	"sleepy": {"CozyBlink": 0.8, "SmileSmall": 0.2},
	"mischievous": {"SmileTricky": 0.8, "EyeBrowsDown": 0.25},
	"yandere": {"YandereSquints": 0.85, "ManiacPupils": 0.9, "SmileManiac": 0.75},
	"puff": {"PuffCheeks": 0.95, "EyeBrowsDown": 0.45},
	"tongue": {"TongueSmile": 0.85, "EyesSquints": 0.35, "EyeBrowsUp": 0.25},
	"neutral": {},
}

const STEP_WOOD := [
	"res://assets/audio/step_wood_1.ogg",
	"res://assets/audio/step_wood_2.ogg",
	"res://assets/audio/step_wood_3.ogg",
	"res://assets/audio/step_wood_4.ogg",
	"res://assets/audio/step_wood_5.ogg",
]
const STEP_CARPET := [
	"res://assets/audio/step_carpet_1.ogg",
	"res://assets/audio/step_carpet_2.ogg",
	"res://assets/audio/step_carpet_3.ogg",
	"res://assets/audio/step_carpet_4.ogg",
	"res://assets/audio/step_carpet_5.ogg",
]
const CARPET_RECTS := [
	[-2.50,  1.56, -3.02, -0.06],
	[-1.35,  0.34,  3.37,  4.21],
	[ 6.04,  9.25, -3.85, -0.35],
	[ 6.49,  8.58, -0.24,  1.85],
	[ 4.87,  5.85, -3.49, -2.83],
	[-7.16, -5.56, -1.81, -0.88],
	[11.88, 14.76, -0.35,  1.67],
]
const STEP_DIST := 0.44

var _step_audio: AudioStreamPlayer3D
var _wood_streams: Array[AudioStream] = []
var _carpet_streams: Array[AudioStream] = []
var _step_dist_acc := 0.0

var talk_amp := 0.0               # 0..1 loudness of her voice right now (drives the mouth)
var conversing := false           # in a voice session: stop wandering, face the player
var follow_player := false
var preview := false              # used by MitaPicker 3D preview stage
var model_path := ""
var _pv_t := 1.2
var _goto_pts: Array = []
var _goto_active := false
var _goto_next := ""
var _carried: Node3D
var _carry_w := 0.0
var _offer_w := 0.0
var _offering := false
var _bring_item: Node3D
var _deliver_mode := ""          # "", "table" or "hand": what to do with a carried item
var _table_spot := {}
var _result_note := ""
var _music_action := ""
var _music_track := ""
var _fridge_item := false
var _stuck_count := 0
var _sit_state := ""            # "", "sitting_down", "sitting", "standing"
var _sit_slot := {}
var _sit_t := 0.0
var _sit_from := Vector3.ZERO
var _sit_w := 0.0
var _edge_w := 0.0              # 0..1: perched on the bed edge (thighs level, shins down); fades out as she lies back
var _edge_out := Vector3.LEFT   # from the bed toward the floor beside it
var _edge_h := Vector3.ZERO     # where her hips are while she sits on the edge
var _hips_a := Vector3.ZERO
var _yaw_a := 0.0
var _yaw_wob := 0.0
var _lie_off := Vector3.ZERO    # small shuffle she settles into after lying down
var _edge_root := Vector3.ZERO
var _edge_cap := false
var _lie_phase := ""            # bed routine: "uncover" (push the blanket off) -> "lay" -> "cover" (pull it back up) -> ""
var _lie_t := 0.0
var _reaching := false
var _reach_w := 0.0
var _reach_pt := Vector3.ZERO
var _bb_gp := Vector3.ZERO      # the blanket corner she is holding
var _bb_held := false
var _annoy_t := 0.0
var _annoy_cd := 0.0
var _was_covered := false
var _pulled := false
var _recover_t := 0.0
var _lie_w := 0.0               # 0 standing .. 1 flat on her back (bed)
var _deferred: Callable = Callable()
var _quiet_finish := false
var _close_cd := 0.0
var _emote := ""
var _emote_left := 0.0
var _forced_clip := ""
var _clip_lib: AnimationLibrary
var _bs_cur := {}

const BUST_FWD := 0.05
const BUST_UP := -0.02
const BUST_SIDE := 0.05
const SCRUNCHY_GLB := preload("res://assets/scrunchy.glb")
const SCRUNCHY_SCALE := 0.82
const SCRUNCHY_SLIDE := 0.02
const WALK_SPEED := 0.98

# Open-floor wander points in Main Hall (avoiding Sofa and Coffee Table)
const WANDER_POINTS := [
	Vector3(-2.6, 0.0,  0.4),
	Vector3(-2.6, 0.0, -2.1),
	Vector3( 2.1, 0.0, -2.2),
	Vector3( 2.0, 0.0,  1.6),
	Vector3(-0.3, 0.0,  2.2),
]

const CLOTH_DEFS := [
	# Skirt pleats (12 chains)
	{"grp": "skirt", "stiff": 96.0, "damp": 9.5, "grav": -1.6, "bones": ["Skirt f 1", "Skirt f 2", "Skirt f 3", "Skirt f End"]},
	{"grp": "skirt", "stiff": 96.0, "damp": 9.5, "grav": -1.6, "bones": ["Skirt b 1", "Skirt b 2", "Skirt b 3", "Skirt b End"]},
	{"grp": "skirt", "stiff": 96.0, "damp": 9.5, "grav": -1.6, "bones": ["Skirt side 3 L", "Skirt side 2 L", "Skirt side 1 L", "Skirt side End L"]},
	{"grp": "skirt", "stiff": 96.0, "damp": 9.5, "grav": -1.6, "bones": ["Skirt side 3 R", "Skirt side 2 R", "Skirt side 1 R", "Skirt side End R"]},
	{"grp": "skirt", "stiff": 96.0, "damp": 9.5, "grav": -1.6, "bones": ["Skirt sidef 3 L", "Skirt sidef 2 L", "Skirt sidef 1 L", "Skirt sidef End L"]},
	{"grp": "skirt", "stiff": 96.0, "damp": 9.5, "grav": -1.6, "bones": ["Skirt sidef 3 R", "Skirt sidef 2 R", "Skirt sidef 1 R", "Skirt sidef End R"]},
	{"grp": "skirt", "stiff": 96.0, "damp": 9.5, "grav": -1.6, "bones": ["Skirt sideff 3 L", "Skirt sideff 2 L", "Skirt sideff 1 L", "Skirt sideff End L"]},
	{"grp": "skirt", "stiff": 96.0, "damp": 9.5, "grav": -1.6, "bones": ["Skirt sideff 3 R", "Skirt sideff 2 R", "Skirt sideff 1 R", "Skirt sideff End R"]},
	{"grp": "skirt", "stiff": 96.0, "damp": 9.5, "grav": -1.6, "bones": ["Skirt sideb 3 L", "Skirt sideb 2 L", "Skirt sideb 1 L", "Skirt sideb End L"]},
	{"grp": "skirt", "stiff": 96.0, "damp": 9.5, "grav": -1.6, "bones": ["Skirt sideb 3 R", "Skirt sideb 2 R", "Skirt sideb 1 R", "Skirt sideb End R"]},
	{"grp": "skirt", "stiff": 96.0, "damp": 9.5, "grav": -1.6, "bones": ["Skirt sidebb 3 L", "Skirt sidebb 2 L", "Skirt sidebb 1 L", "Skirt sidebb End L"]},
	{"grp": "skirt", "stiff": 96.0, "damp": 9.5, "grav": -1.6, "bones": ["Skirt sidebb 3 R", "Skirt sidebb 2 R", "Skirt sidebb 1 R", "Skirt sidebb End R"]},
	# Sweater bottom hem & chest drape (8 chains)
	{"grp": "sweater", "stiff": 88.0, "damp": 10.5, "grav": -1.5, "bones": ["Sweater f 3 L", "Sweater f 2 L", "Sweater f L", "Sweater f End L"]},
	{"grp": "sweater", "stiff": 88.0, "damp": 10.5, "grav": -1.5, "bones": ["Sweater f 3 R", "Sweater f 2 R", "Sweater f R", "Sweater f End R"]},
	{"grp": "sweater", "stiff": 88.0, "damp": 10.5, "grav": -1.5, "bones": ["Sweater", "Sweater f 2", "Sweater f 3", "Sweater End f"]},
	{"grp": "sweater", "stiff": 88.0, "damp": 10.5, "grav": -1.5, "bones": ["Sweater side 3 L", "Sweater side 2 L", "Sweater side L", "Sweater side End L"]},
	{"grp": "sweater", "stiff": 88.0, "damp": 10.5, "grav": -1.5, "bones": ["Sweater side 3 R", "Sweater side 2 R", "Sweater side R", "Sweater side End R"]},
	{"grp": "sweater", "stiff": 88.0, "damp": 10.5, "grav": -1.5, "bones": ["Sweater b 3 L", "Sweater b 2 L", "Sweater b L", "Sweater b End L"]},
	{"grp": "sweater", "stiff": 88.0, "damp": 10.5, "grav": -1.5, "bones": ["Sweater b 3 R", "Sweater b 2 R", "Sweater b R", "Sweater b End R"]},
	{"grp": "sweater", "stiff": 88.0, "damp": 10.5, "grav": -1.5, "bones": ["Sweater b 3", "Sweater b 2", "Sweater b", "Sweater End b"]},
	# Hair & neck bow (8 chains)
	{"grp": "hair", "stiff": 30.0, "damp": 5.2, "grav": -6.4, "bones": ["Tail 1 L", "Tail 2 L", "Tail 3 L", "Tail 4 L", "Tail End L"]},
	{"grp": "hair", "stiff": 30.0, "damp": 5.2, "grav": -6.4, "bones": ["Tail 1 R", "Tail 2 R", "Tail 3 R", "Tail 4 R", "Tail End R"]},
	{"grp": "hair", "stiff": 78.0, "damp": 9.5, "grav": -2.4, "bones": ["BangHair1 1", "BangHair1 2", "BangHair1 3"]},
	{"grp": "hair", "stiff": 78.0, "damp": 9.5, "grav": -2.4, "bones": ["BangHair2 1", "BangHair2 2", "BangHair2 3"]},
	{"grp": "hair", "stiff": 64.0, "damp": 8.5, "grav": -3.0, "bones": ["HairSide1 L", "HairSide2 L", "HairSide3 L"]},
	{"grp": "hair", "stiff": 64.0, "damp": 8.5, "grav": -3.0, "bones": ["HairSide1 R", "HairSide2 R", "HairSide3 R"]},
	{"grp": "hair", "stiff": 90.0, "damp": 11.0, "grav": -1.8, "bones": ["BowDown1", "BowDown2"]},
	{"grp": "hair", "stiff": 90.0, "damp": 11.0, "grav": -1.8, "bones": ["BowUp1", "BowUp2"]},
]


# Skirt is deformed per vertex on the GPU: hem is stretched down from the waist and every
# vertex is pushed out of the pelvis/thigh capsules, so the cloth drapes continuously over
# her instead of tearing between independently swinging bone chains.
const SKIRT_SHADER := """
shader_type spatial;
render_mode cull_disabled, diffuse_lambert_wrap, specular_disabled;
uniform sampler2D tex : source_color, filter_linear_mipmap, repeat_enable;
uniform vec3 hip_a; uniform vec3 hip_b; uniform float hip_r = 0.125;
uniform vec3 l_a; uniform vec3 l_b; uniform vec3 r_a; uniform vec3 r_b;
uniform vec2 thigh_r = vec2(0.125, 0.095);
uniform float waist_y = 1.0;
uniform float stretch = 1.32;
uniform vec3 back_dir = vec3(0.0, 0.0, 1.0);
uniform float back_squeeze = 0.72;
uniform float squeeze = 0.9;
uniform vec3 hip_c;

vec3 push_capsule(vec3 p, vec3 a, vec3 b, float ra, float rb) {
	vec3 ab = b - a;
	float t = clamp(dot(p - a, ab) / max(dot(ab, ab), 1e-6), 0.0, 1.0);
	vec3 c = a + ab * t;
	vec3 d = p - c;
	float r = mix(ra, rb, t);
	float l = length(d);
	if (l < r) {
		p = c + (l > 1e-5 ? d / l : vec3(0.0, 0.0, 1.0)) * r;
	}
	return p;
}

uniform float sit = 0.0;

vec3 drape(vec3 p, vec3 a, vec3 b, float ra, float rb) {
	vec3 ab = b - a;
	float t = clamp(dot(p - a, ab) / max(dot(ab, ab), 1e-6), 0.0, 1.0);
	vec3 c = a + ab * t;
	vec2 dh = p.xz - c.xz;
	float r = mix(ra, rb, t) + 0.012;
	float top = c.y + sqrt(max(r * r - dot(dh, dh), 0.0));
	if (dot(dh, dh) < r * r && p.y < top && p.y > c.y - r) p.y = top;
	return p;
}

void vertex() {
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	if (w.y < waist_y) {
		w.y = waist_y - (waist_y - w.y) * stretch;
	}
	// pull the flared skirt in toward her body; the capsules below keep it off the skin
	float depth = clamp((waist_y - w.y) / 0.04, 0.0, 1.0); // waistband stays put, hem pulls in
	w.xz = hip_c.xz + (w.xz - hip_c.xz) * mix(1.0, squeeze, depth);
	float behind = max(dot(w.xz - hip_c.xz, back_dir.xz), 0.0); // extra pull-in behind her so the rear is not a bell
	w.xz -= back_dir.xz * behind * (1.0 - back_squeeze) * depth;
	vec3 s = w;      // seated: cloth lies over the thighs instead of being pushed out sideways/down (that tore it)
	s = push_capsule(s, hip_a, hip_b, hip_r, hip_r);
	s = drape(s, l_a, l_b, thigh_r.x, thigh_r.y);
	s = drape(s, r_a, r_b, thigh_r.x, thigh_r.y);
	w = push_capsule(w, hip_a, hip_b, hip_r, hip_r);
	w = push_capsule(w, l_a, l_b, thigh_r.x, thigh_r.y);
	w = push_capsule(w, r_a, r_b, thigh_r.x, thigh_r.y);
	w = mix(w, s, sit);
	VERTEX = (inverse(MODEL_MATRIX) * vec4(w, 1.0)).xyz;
}

void fragment() {
	ALBEDO = texture(tex, UV).rgb;
	ROUGHNESS = 0.85;
}
"""

# Sweater drape: cloth is smooth-pushed out of two bust spheres (rounded, no hard crease) and the
# band below the bust is carried forward so the fabric falls from the bust instead of clinging.
const SWEATER_SHADER := """
shader_type spatial;
render_mode cull_disabled, diffuse_lambert_wrap, specular_disabled;
uniform sampler2D tex : source_color, filter_linear_mipmap, repeat_enable;
uniform vec3 bust_l; uniform vec3 bust_r;
uniform float bust_rad = 0.075;
uniform float soft = 0.035;
uniform vec3 fwd = vec3(0.0, 0.0, -1.0);
uniform float fall = 0.018;
uniform float fall_len = 0.14;

vec3 soft_push(vec3 p, vec3 c, float r, float k) {
	vec3 d = p - c;
	float l = length(d);
	if (l > r + 4.0 * k) return p;
	float nl = 0.5 * (l + r + sqrt((l - r) * (l - r) + k * k));
	return c + (l > 1e-5 ? d / l : fwd) * nl;
}

void vertex() {
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float below = clamp((bust_l.y - 0.02 - w.y) / fall_len, 0.0, 1.0);
	float front = clamp(dot(w - bust_l, fwd) * 12.0 + 0.5, 0.0, 1.0);
	float mid = 1.0 - clamp(abs(w.y - (bust_l.y - 0.02 - fall_len * 0.5)) / (fall_len * 0.5), 0.0, 1.0);
	w += fwd * fall * mid * front;
	// ease the torso outward (more at the back) so the knit is not shrink-wrapped, and drop the cropped hem
	vec3 tc = 0.5 * (bust_l + bust_r);
	vec2 rel = w.xz - (tc.xz - fwd.xz * 0.07); // measure from the spine, not the bust
	float rad = length(rel);
	float zone = 1.0 - smoothstep(0.16, 0.24, rad); // torso only, sleeves untouched
	float vert = smoothstep(tc.y - 0.30, tc.y - 0.08, w.y) * (1.0 - smoothstep(tc.y + 0.10, tc.y + 0.20, w.y));
	float loosen = zone * vert;
	float behind = clamp(dot(rel, -fwd.xz) / 0.12, 0.0, 1.0);
	if (rad > 1e-4) w.xz += rel / rad * (0.012 + 0.018 * behind) * loosen;
	float hem_top = tc.y - 0.10;
	float hem_zone = 1.0 - smoothstep(0.22, 0.32, rad);
	if (w.y < hem_top) w.y = mix(w.y, hem_top - (hem_top - w.y) * 1.55, hem_zone); // stretch the lower knit down so the hem reaches the skirt
	w = soft_push(w, bust_l, bust_rad, soft);
	w = soft_push(w, bust_r, bust_rad, soft);
	VERTEX = (inverse(MODEL_MATRIX) * vec4(w, 1.0)).xyz;
}

void fragment() {
	ALBEDO = texture(tex, UV).rgb;
	ROUGHNESS = 0.9;
}
"""

# Hair: same albedo, but verts are eased out of the torso/shoulder volumes so strands drape over
# her instead of through the sweater, and the mesh is inflated slightly so thin cards read as locks.
const HAIR_SHADER := """
shader_type spatial;
// original is Poiyomi flat lighting + back-face culling: wrapped diffuse, no specular
render_mode diffuse_lambert_wrap, specular_disabled;
uniform sampler2D tex : source_color, filter_linear_mipmap, repeat_enable;
uniform vec3 hips; uniform vec3 chest; uniform vec3 neck;
uniform vec3 l_sh; uniform vec3 l_el; uniform vec3 r_sh; uniform vec3 r_el;
uniform vec3 fwd = vec3(0.0, 0.0, -1.0);

vec3 push_capsule(vec3 p, vec3 a, vec3 b, float r) {
	vec3 ab = b - a;
	float t = clamp(dot(p - a, ab) / max(dot(ab, ab), 1e-6), 0.0, 1.0);
	vec3 c = a + ab * t;
	vec3 d = p - c;
	float l = length(d);
	if (l < r) p = c + (l > 1e-5 ? d / l : -fwd) * r;
	return p;
}

void vertex() {
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float below = 1.0 - smoothstep(neck.y - 0.10, neck.y - 0.02, w.y); // head hair is left alone
	vec3 q = push_capsule(w, hips + vec3(0.0, 0.05, 0.0), chest + vec3(0.0, 0.03, 0.0), 0.165);
	q = push_capsule(q, chest, neck, 0.15);
	q = push_capsule(q, l_sh, l_el, 0.085);
	q = push_capsule(q, r_sh, r_el, 0.085);
	w = mix(w, q, below);
	VERTEX = (inverse(MODEL_MATRIX) * vec4(w, 1.0)).xyz;
}

void fragment() {
	vec4 t = texture(tex, UV);
	ALBEDO = t.rgb;
	ALPHA = t.a;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}
"""

var _model: Node3D
var _skirt_mat: ShaderMaterial
var _sweater_mat: ShaderMaterial
var _hair_mat: ShaderMaterial
var _skel: Skeleton3D
var _anim: AnimationPlayer
var _head_mesh: MeshInstance3D
var _bones := {}       # name -> int
var _bs_idx := {}      # blendshape name -> int
var _cloth_chains := []

var _target_idx := 0
var _idle_timer := 0.0
var _stuck_timer := 0.0
var _anim_t := 0.0
var _blink_timer := 2.4
var _blink_amt := 0.0
var _walk_blend := 0.0
var _moving := false
var _speed := 0.0
var _yaw_vel := 0.0
var _glance_t := 2.0
var _glance_yaw := 0.0
var _last_dt := 0.016
var _idle_anim := "Idle"
var _gaze_yaw := 0.0
var _gaze_pitch := 0.0

# coffee chore: she walks to the kitchen, opens/closes the door behind her, and brews a cup herself
const BREW_WAIT_MAX := 45.0
const DOOR_NAME := "DoorPhysic Kitchen-Main"
const DOOR_HALL := Vector3(-4.2, 0.0, 0.5)
const DOOR_KITCHEN := Vector3(-6.0, 0.0, 0.5)
const DOOR_PASS := Vector3(-5.15, 0.0, 0.5)
const MAKER_SPOT := Vector3(-8.1, 0.0, 0.45)
const FRIDGE_SPOT := Vector3(-9.15, 0.0, -1.40)
const FRIDGE_WAY := [Vector3(-6.4, 0.0, -0.2), Vector3(-6.6, 0.0, -1.3)]   # the fridge is in a passage behind the island
var _chore := ""
var _chore_step := ""
var _after_route := ""
var _chore_t := 0.0
var _chore_total := 0.0
var _chore_cd := 25.0
var _route: Array[Vector3] = []
var _arrived := false
var _maker: CoffeeMakerProp
var _door_mine := false
var _drink_cup: SmallProp
var _snack: SmallProp


func _ready() -> void:
	if not preview:
		add_to_group("mita")
	collision_layer = 1
	collision_mask = 1
	floor_snap_length = 0.3
	floor_max_angle = deg_to_rad(40.0)
	safe_margin = 0.02

	var col := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.24
	cap.height = 1.68
	col.shape = cap
	col.position = Vector3(0.0, 0.84, 0.0)
	add_child(col)

	if not preview:
		position = WANDER_POINTS[0]
		_setup_footstep_audio()
	_build_model(model_path if model_path != "" else MitaModels.selected()["file"])
	_idle_timer = randf_range(2.5, 5.0)


func _setup_footstep_audio() -> void:
	_step_audio = AudioStreamPlayer3D.new()
	_step_audio.name = "MitaFootsteps"
	_step_audio.position = Vector3(0.0, 0.08, 0.0)
	_step_audio.unit_size = 1.6
	_step_audio.max_distance = 11.0
	_step_audio.attenuation_filter_cutoff_hz = 6500.0
	add_child(_step_audio)
	for p in STEP_WOOD:
		if ResourceLoader.exists(p):
			_wood_streams.append(load(p) as AudioStream)
	for p in STEP_CARPET:
		if ResourceLoader.exists(p):
			_carpet_streams.append(load(p) as AudioStream)


func _update_footsteps(delta: float, horiz_speed: float) -> void:
	if not _step_audio or horiz_speed < 0.25 or not is_on_floor():
		_step_dist_acc = STEP_DIST * 0.65
		return
	_step_dist_acc += horiz_speed * delta
	if _step_dist_acc >= STEP_DIST:
		_step_dist_acc -= STEP_DIST
		var px := global_position.x
		var pz := global_position.z
		var on_carpet := false
		for r in CARPET_RECTS:
			if px >= r[0] and px <= r[1] and pz >= r[2] and pz <= r[3]:
				on_carpet = true
				break
		var pool := _carpet_streams if on_carpet else _wood_streams
		if pool.is_empty():
			return
		var st := pool[randi() % pool.size()]
		if st:
			_step_audio.stream = st
			_step_audio.volume_db = -9.5 if on_carpet else -6.5
			_step_audio.pitch_scale = randf_range(0.95, 1.09)
			_step_audio.play()


func _build_model(path: String) -> void:
	if _model:
		if _anim and _anim.mixer_applied.is_connected(_on_mixer_applied):
			_anim.mixer_applied.disconnect(_on_mixer_applied)
		remove_child(_model)
		_model.queue_free()
	_bones.clear()
	_bs_idx.clear()
	_skirt_mat = null
	_sweater_mat = null
	_hair_mat = null
	_model = (load(path) as PackedScene).instantiate()
	_model.scale = Vector3.ONE
	_model.rotation.y = PI
	_soften_lighting(_model)
	add_child(_model)
	_skel = _model.find_child("Skeleton3D", true, false) as Skeleton3D
	_head_mesh = _model.find_child("Head_1", true, false) as MeshInstance3D
	_anim = _model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	_cache_bones()
	_cache_blendshapes()
	_setup_animations()
	_init_cloth_chains()
	_setup_skirt_shader()
	_setup_sweater_shader()
	_setup_hair_shader()
	if _model.find_child("Skirt_0", true, false):   # ponytail ties only fit the original outfit
		_attach_scrunchies()


func swap_model(id: String) -> void:
	MitaModels.save(id)
	_build_model(MitaModels.selected()["file"])



# The game lights her with flat toon shading: wrap the diffuse so sun/shade never goes harsh black.
func _soften_lighting(node: Node) -> void:
	if node is MeshInstance3D:
		var mesh := (node as MeshInstance3D).mesh
		if mesh:
			for i in range(mesh.get_surface_count()):
				var m := mesh.surface_get_material(i) as StandardMaterial3D
				if m:
					m.diffuse_mode = BaseMaterial3D.DIFFUSE_LAMBERT_WRAP
					m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	for c in node.get_children():
		_soften_lighting(c)


func _disable_shadows(node: Node) -> void:
	if node is MeshInstance3D:
		(node as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for c in node.get_children():
		_disable_shadows(c)


func _cache_bones() -> void:
	if not _skel:
		return
	for nm in [
		"Hips", "Spine", "Chest", "Neck2", "Head", "Left Eye", "Right Eye",
		"Left arm", "Left elbow", "Right arm", "Right elbow", "Left wrist", "Right wrist",
		"Left leg", "Left knee", "Right leg", "Right knee", "Left ankle", "Right ankle",
	]:
		var idx := _skel.find_bone(nm)
		if idx >= 0:
			_bones[nm] = idx


func _cache_blendshapes() -> void:
	if not _head_mesh:
		return
	for bname in ["Blink", "CozyBlink", "EyesSquints", "SmileSmall", "Smile :3", "EyeBrowsDown"]:
		var bi := _head_mesh.find_blend_shape_by_name(bname)
		if bi >= 0:
			_bs_idx[bname] = bi


func _setup_animations() -> void:
	if not _anim:
		return
	var lib := _anim.get_animation_library("")
	if lib:
		if _clip_lib == null:
			var cinst := MITA_CLIPS.instantiate()
			var cap := cinst.find_child("AnimationPlayer", true, false) as AnimationPlayer
			if cap:
				_clip_lib = cap.get_animation_library("")
			cinst.queue_free()
		if _clip_lib:
			for cname in _clip_lib.get_animation_list():
				if not lib.has_animation(cname):
					lib.add_animation(cname, _clip_lib.get_animation(cname).duplicate())
	for nm in ["Idle", "Walk", "Tired", "Hello", "Cheerful", "Ask", "Selfie", "Monitor", "Oi", "Gift", "Wait"]:
		if _anim.has_animation(nm):
			_anim.get_animation(nm).loop_mode = Animation.LOOP_LINEAR
	_anim.callback_mode_process = AnimationPlayer.ANIMATION_CALLBACK_MODE_PROCESS_PHYSICS
	_anim.mixer_applied.connect(_on_mixer_applied)
	if _forced_clip != "" and _anim.has_animation(_forced_clip):
		_anim.play(_forced_clip)
	elif _anim.has_animation(_idle_anim):
		_anim.play(_idle_anim)
	elif _anim.has_animation("Idle"):
		_anim.play("Idle")


func _init_cloth_chains() -> void:
	_cloth_chains.clear()
	if not _skel:
		return
	var skel_xf := _skel.global_transform
	var hip_rest := _skel.get_bone_global_rest(_bones.get("Hips", 0)).origin
	for ci in range(CLOTH_DEFS.size()):
		var cfg: Dictionary = CLOTH_DEFS[ci]
		var bnames: Array = cfg["bones"]
		var idxs: Array[int] = []
		var valid := true
		for bn in bnames:
			var bi := _skel.find_bone(str(bn))
			if bi < 0:
				valid = false
				break
			idxs.append(bi)
		if not valid or idxs.size() < 2:
			continue

		var anchor_p := _skel.get_bone_parent(idxs[0])
		if anchor_p < 0:
			continue
		var anchor_rest_b_inv := _skel.get_bone_global_rest(anchor_p).basis.inverse()
		var r0 := _skel.get_bone_global_rest(idxs[0]).origin

		var seg_lens: Array[float] = []
		var rest_offs: Array[Vector3] = []
		var min_radii: Array[float] = []
		var rest_dirs_p: Array[Vector3] = []
		var pos_w: Array[Vector3] = []
		var vel_w: Array[Vector3] = []

		for k in range(idxs.size()):
			var rk := _skel.get_bone_global_rest(idxs[k]).origin
			rest_offs.append(anchor_rest_b_inv * (rk - r0))
			min_radii.append(maxf(Vector2(rk.x - hip_rest.x, rk.z - hip_rest.z).length() * 0.98, 0.125))
			pos_w.append(skel_xf * rk)
			vel_w.append(Vector3.ZERO)
			if k + 1 < idxs.size():
				var rnext := _skel.get_bone_global_rest(idxs[k + 1]).origin
				var d := rnext - rk
				seg_lens.append(maxf(d.length(), 0.015))
				var pk := _skel.get_bone_parent(idxs[k])
				var pb_inv := _skel.get_bone_global_rest(pk).basis.inverse()
				rest_dirs_p.append((pb_inv * d.normalized()).normalized())

		_cloth_chains.append({
			"grp": cfg["grp"],
			"stiff": float(cfg["stiff"]),
			"damp": float(cfg["damp"]),
			"grav": float(cfg["grav"]),
			"phase": float(ci) * 0.73 if cfg["grp"] == "hair" else 0.0, # hems flutter in sync so neighbours do not tear apart
			"bones": idxs,
			"anchor_parent": anchor_p,
			"seg_lens": seg_lens,
			"rest_offs": rest_offs,
			"min_radii": min_radii,
			"rest_dirs_p": rest_dirs_p,
			"pos": pos_w,
			"vel": vel_w,
		})


# Whisker steering: probe ahead, take the first unblocked angle.
func _avoid(ndir: Vector3) -> Vector3:
	for ang in [0.0, 0.6, -0.6, 1.2, -1.2]:
		var d := ndir.rotated(Vector3.UP, ang)
		if not test_move(global_transform, d * 0.35):
			return d
	return ndir


func _physics_process(delta: float) -> void:
	_last_dt = delta
	_anim_t += delta
	if preview:
		_update_facial_expressions(delta)
		_pv_t -= delta
		if _pv_t <= 0.0:
			_pv_t = randf_range(2.2, 4.0)
			emote(["happy", "playful", "shy", "mischievous", "excited", "neutral"].pick_random(), 2.6)
		return
	if not is_on_floor():
		velocity.y -= 9.8 * delta
	else:
		velocity.y = 0.0

	_sit_model_yaw(delta)
	if _sit_state != "":
		_sit_tick(delta)
		_update_facial_expressions(delta)
		return

	var want_speed := 0.0
	if _forced_clip != "":
		want_speed = 0.0
		_moving = false
		_yaw_vel = lerpf(_yaw_vel, 0.0, minf(1.0, 6.0 * delta))
	elif _chore != "":
		want_speed = _chore_tick(delta)
	elif _moving:
		want_speed = _steer(WANDER_POINTS[_target_idx], delta, 0.22, true)
		if _arrived:
			_moving = false
			_stuck_timer = 0.0
			_idle_timer = randf_range(4.0, 8.0)
			_idle_anim = "Tired" if (randf() < 0.15) else "Idle"
	else:
		_yaw_vel = lerpf(_yaw_vel, 0.0, minf(1.0, 6.0 * delta))
		_idle_timer -= delta
		_chore_cd -= delta
		if conversing:
			_face_player_gently(delta)
			_come_close_tick(delta)
		if follow_player and _chore == "":
			_follow_tick()
		if _idle_timer <= 0.0 and conversing:
			_idle_timer = 1.0                # she is in a conversation: stay put instead of wandering off
		if _idle_timer <= 0.0:
			var snack_ok: bool = _find_snack() != null and _fridge() != null and not _fridge().get("is_open")
			if _chore_cd <= 0.0 and _can_start_coffee() and (not snack_ok or randf() < 0.5):
				start_coffee_chore()
			elif _chore_cd <= 0.0 and snack_ok and global_position.x > -5.4:
				start_snack_chore()
			else:
				_target_idx = (_target_idx + 1) % WANDER_POINTS.size()
				_moving = true

	# eased acceleration / braking, always moving along her facing so feet never skate sideways
	_speed = move_toward(_speed, want_speed, (1.5 if want_speed > _speed else 2.6) * delta)
	var fwd := -global_transform.basis.z
	velocity.x = fwd.x * _speed
	velocity.z = fwd.z * _speed
	var pre_pos := global_position
	move_and_slide()
	var horiz_speed := Vector2(global_position.x - pre_pos.x, global_position.z - pre_pos.z).length() / maxf(delta, 0.001)
	_update_footsteps(delta, horiz_speed)
	if _moving and _speed > 0.4 and horiz_speed < 0.18:
		_stuck_timer += delta
		if _stuck_timer > 0.8:
			_stuck_timer = 0.0
			if _chore != "":
				_on_chore_stuck()
			else:
				_target_idx = (_target_idx + 1) % WANDER_POINTS.size()
	else:
		_stuck_timer = 0.0

	_glance_t -= delta
	if _glance_t <= 0.0:
		_glance_t = randf_range(1.8, 4.5)
		_glance_yaw = 0.0 if _moving else randf_range(-0.5, 0.5)

	_walk_blend = lerpf(_walk_blend, clampf(horiz_speed / WALK_SPEED, 0.0, 1.0), minf(1.0, 6.0 * delta))

	if _anim:
		if _forced_clip != "" and _anim.has_animation(_forced_clip):
			if _anim.current_animation != _forced_clip:
				_anim.play(_forced_clip, 0.35)
			_anim.speed_scale = 1.0
		else:
			# hysteresis so the clip never flickers between walk and idle
			var walking := _speed > (0.12 if _anim.current_animation == "Walk" else 0.3)
			var want := "Walk" if walking else _idle_anim
			if not _anim.has_animation(want):
				want = "Idle"
			if _anim.current_animation != want and _anim.has_animation(want):
				_anim.play(want, 0.45 if walking else 0.75)
			_anim.speed_scale = clampf(_speed / WALK_SPEED, 0.55, 1.1) if want == "Walk" else 1.0

	_update_facial_expressions(delta)




# Steer toward a point with eased turning; sets _arrived and returns the speed to walk at.
func _steer(target: Vector3, delta: float, radius: float, slow_near: bool) -> float:
	var dir := target - global_position
	dir.y = 0.0
	var dist := dir.length()
	_arrived = dist < radius
	if _arrived:
		return 0.0
	var ndir := _avoid(dir / dist)
	var yaw_err := angle_difference(rotation.y, atan2(-ndir.x, -ndir.z))
	_yaw_vel = lerpf(_yaw_vel, clampf(yaw_err * 4.0, -3.0, 3.0), minf(1.0, 7.0 * delta))
	rotation.y += _yaw_vel * delta
	var near := clampf(dist / 0.7, 0.35, 1.0) if slow_near else 1.0
	return WALK_SPEED * clampf(1.0 - absf(yaw_err) / 1.1, 0.0, 1.0) * near


func _find_maker() -> CoffeeMakerProp:
	if not is_instance_valid(_maker):
		_maker = get_tree().root.find_child("CoffeeMaker_Prop", true, false) as CoffeeMakerProp
	return _maker


func _door() -> Node:
	return get_tree().root.find_child(DOOR_NAME, true, false)


func _can_start_coffee() -> bool:
	var m := _find_maker()
	if not m or m.is_held() or m.is_brewing or not m.is_powered():
		return false
	var p := m.global_position   # only if it is still in the kitchen, where her route leads
	return p.x < -6.0 and p.x > -10.0 and p.z > -3.0 and p.z < 1.6 and global_position.x > -5.4


func start_coffee_chore(deliver := "") -> void:
	_chore = "coffee"
	_chore_total = 0.0
	_door_mine = false
	_deliver_mode = deliver
	_result_note = ""
	_go([DOOR_HALL], "open_door_in")


func _fridge_way_back() -> Array:
	return [FRIDGE_WAY[1], FRIDGE_WAY[0], DOOR_KITCHEN]


func _fridge() -> Node:
	return get_tree().root.find_child("FridgeHinge", true, false)


func _find_snack() -> SmallProp:
	var options: Array[SmallProp] = []
	for n in get_tree().root.find_children("*", "RigidBody3D", true, false):
		var sp := n as SmallProp
		if sp and not sp.is_queued_for_deletion() and sp.get_meta("home", "") == "fridge" and not sp.is_held():
			if sp.action_mode == "eat" or (sp.action_mode == "drinkbox" and sp.liquid_level > 0.4):
				options.append(sp)
	return options.pick_random() if not options.is_empty() else null


func start_snack_chore() -> void:
	_chore = "snack"
	_chore_total = 0.0
	_door_mine = false
	_snack = null
	_go([DOOR_HALL], "open_door_in")


func _go(points: Array, next_step: String) -> void:
	_route.clear()
	var cur := global_position
	for p in points:
		var dest := p as Vector3
		for w in _plan_leg(cur, dest):
			_route.append(w)
		cur = dest
	_after_route = next_step
	_moving = true
	_stuck_timer = 0.0
	_chore_step = "walking"


# ── path planning: A* over free floor (the furniture is never in her way) ───

const GRID := 0.3

func _line_free(a: Vector3, b: Vector3) -> bool:
	var d := Vector2(b.x - a.x, b.z - a.z).length()
	var n := maxi(int(d / 0.25), 1)
	for k in range(1, n + 1):
		var p := a.lerp(b, float(k) / float(n))
		if not _free_at(p):
			return false
	return true


# Waypoints from a to b (b included). Straight when the way is clear or when the leg crosses a doorway.
func _plan_leg(a: Vector3, b: Vector3) -> Array:
	var d := Vector2(b.x - a.x, b.z - a.z).length()
	var crosses_door := (a.x > -5.8 and a.x < -4.6) or (b.x > -5.8 and b.x < -4.6) or ((a.x - -5.2) * (b.x - -5.2) < 0.0)
	if d < 1.0 or crosses_door or _line_free(a, b):
		return [b]
	var path := _astar(a, b)
	return path if not path.is_empty() else [b]


func _astar(a: Vector3, b: Vector3) -> Array:
	var lo := Vector2(minf(a.x, b.x) - 3.0, minf(a.z, b.z) - 3.0)
	var hi := Vector2(maxf(a.x, b.x) + 3.0, maxf(a.z, b.z) + 3.0)
	var w := int((hi.x - lo.x) / GRID) + 1
	var h := int((hi.y - lo.y) / GRID) + 1
	if w * h > 3600:
		return []
	var cell := func(p: Vector3) -> Vector2i: return Vector2i(int((p.x - lo.x) / GRID), int((p.z - lo.y) / GRID))
	var center := func(c: Vector2i) -> Vector3: return Vector3(lo.x + (c.x + 0.5) * GRID, 0.0, lo.y + (c.y + 0.5) * GRID)
	var free_cache := {}
	var is_free := func(c: Vector2i) -> bool:
		if c.x < 0 or c.y < 0 or c.x >= w or c.y >= h:
			return false
		var cc: Vector3 = center.call(c)
		if Vector2(cc.x - a.x, cc.z - a.z).length() < 0.7:
			return true       # wherever she stands now she can leave from
		if not free_cache.has(c):
			free_cache[c] = _free_at(center.call(c))
		return free_cache[c]
	var start: Vector2i = cell.call(a)
	var goal: Vector2i = cell.call(b)
	free_cache[start] = true     # we are standing here
	if not is_free.call(goal):
		var found := false
		for r in range(1, 5):    # goal blocked: nearest free cell
			for dx in range(-r, r + 1):
				for dy in range(-r, r + 1):
					var c := Vector2i(goal.x + dx, goal.y + dy)
					if not found and is_free.call(c):
						goal = c
						found = true
			if found:
				break
		if not found:
			return []
	var open: Array = [start]
	var g := {start: 0.0}
	var came := {}
	var f := {start: Vector2(start).distance_to(Vector2(goal))}
	var closed := {}
	var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]
	var iters := 0
	while not open.is_empty() and iters < 4000:
		iters += 1
		var bi := 0
		for k in range(1, open.size()):
			if float(f[open[k]]) < float(f[open[bi]]):
				bi = k
		var cur: Vector2i = open[bi]
		open.remove_at(bi)
		if cur == goal:
			break
		closed[cur] = true
		for dv in dirs:
			var nb: Vector2i = cur + dv
			if closed.has(nb) or not is_free.call(nb):
				continue
			if dv.x != 0 and dv.y != 0 and (not is_free.call(Vector2i(cur.x + dv.x, cur.y)) or not is_free.call(Vector2i(cur.x, cur.y + dv.y))):
				continue     # no cutting corners
			var ng := float(g[cur]) + (1.414 if dv.x != 0 and dv.y != 0 else 1.0)
			if not g.has(nb) or ng < float(g[nb]):
				g[nb] = ng
				came[nb] = cur
				f[nb] = ng + Vector2(nb).distance_to(Vector2(goal))
				if not open.has(nb):
					open.append(nb)
	if not came.has(goal) and goal != start:
		return []
	var cells: Array = [goal]
	while came.has(cells[0]):
		cells.push_front(came[cells[0]])
	var pts: Array = []
	for c in cells:
		pts.append(center.call(c))
	pts[pts.size() - 1] = Vector3(b.x, 0.0, b.z) if _free_at(b) else pts[pts.size() - 1]
	# string-pull: drop waypoints that a straight walk can skip
	var out: Array = []
	var anchor := a
	var i2 := 0
	while i2 < pts.size():
		var far := i2
		for k in range(pts.size() - 1, i2 - 1, -1):
			if _line_free(anchor, pts[k]):
				far = k
				break
		out.append(pts[far])
		anchor = pts[far]
		i2 = far + 1
	return out



# Blocked while on a task: if we are nearly there, call it arrived; otherwise sidestep around the obstacle a few times.
func _on_chore_stuck() -> void:
	if _moving and not _route.is_empty():
		var dest: Vector3 = _route[_route.size() - 1]
		if Vector2(dest.x - global_position.x, dest.z - global_position.z).length() < 1.8:
			_route.clear()
			_moving = false
			_chore_step = _after_route
			_chore_t = 0.0
			_stuck_count = 0
			return
		_stuck_count += 1
		if _stuck_count > 4:
			_stuck_count = 0
			_abort_chore()
			return
		var fwd := -global_transform.basis.z
		for ang in [PI * 0.5, -PI * 0.5, PI * 0.75, -PI * 0.75]:
			var p := global_position + fwd.rotated(Vector3.UP, ang) * 1.0
			p.y = 0.0
			if _free_at(p):
				_route.push_front(p)
				return
	_abort_chore()


func _abort_chore() -> void:
	# stuck somewhere: head back out through the door if she is in the kitchen, otherwise just stop
	if global_position.x < -5.4:
		_route.clear()
		_moving = false
		_chore_step = "leave"
		_chore_t = 0.0
	else:
		_finish_chore()


func _finish_chore() -> void:
	var done := _chore
	_goto_active = false
	_goto_next = ""
	_offering = false
	if _carried and is_instance_valid(_carried):
		_release_carried(global_position - global_transform.basis.z * 0.6, "")   # never leave with something stuck in her hands
	var d := _door()
	if d and _door_mine and d.get("is_open"):
		d.call("interact_from", self)
	_door_mine = false
	_chore = ""
	_chore_step = ""
	_route.clear()
	_moving = false
	_idle_anim = "Idle"
	_idle_timer = randf_range(6.0, 12.0)
	_chore_cd = randf_range(70.0, 130.0)
	if done != "" and not _quiet_finish:
		chore_finished.emit(done, _result_note)
	_result_note = ""


func _open_door() -> void:
	var d := _door()
	if d and not d.get("is_open"):
		d.call("interact_from", self)
		_door_mine = true


func _close_door() -> void:
	var d := _door()
	if d and _door_mine and d.get("is_open"):
		d.call("interact_from", self)
	_door_mine = false


func _face(point: Vector3, delta: float) -> float:
	var d := point - global_position
	return angle_difference(rotation.y, atan2(-d.x, -d.z))


func _chore_tick(delta: float) -> float:
	_chore_t += delta
	_chore_total += delta
	if _chore_total > 180.0:
		_abort_chore()
		return 0.0
	if _moving and not _route.is_empty():
		var last := _route.size() == 1
		var ws := _steer(_route[0], delta, 0.22 if last else 0.4, last)
		if _arrived:
			_route.pop_front()
			if _route.is_empty():
				_moving = false
				_chore_step = _after_route
				_chore_t = 0.0
		return ws

	_yaw_vel = lerpf(_yaw_vel, 0.0, minf(1.0, 6.0 * delta))
	var m := _find_maker()
	match _chore_step:
		"open_door_in":
			if _chore_t < 0.05:
				_open_door()
			elif _chore_t > 0.6:
				_go([DOOR_PASS, DOOR_KITCHEN], "close_door_in")
		"close_door_in":
			if _chore_t < 0.05:
				_close_door()
			elif _chore_t > 0.5:
				if _goto_active:
					_go(_goto_pts, "arrive")
				elif _chore == "snack":
					_go(FRIDGE_WAY + [FRIDGE_SPOT], "face_fridge")
				else:
					_go([MAKER_SPOT], "face_machine")
		"face_machine":
			var err := _face(m.global_position, delta) if m else 0.0
			rotation.y += clampf(err, -2.2 * delta, 2.2 * delta)
			if absf(err) < 0.08 or _chore_t > 1.6:
				_chore_step = "brew"
				_chore_t = 0.0
		"brew":
			if not m or m.is_held() or not m.is_powered():
				_chore_step = "leave"
			else:
				var cup := m.mita_prepare()
				_drink_cup = cup
				if cup and cup.liquid_kind == "coffee" and cup.liquid_level > 0.5:
					_chore_step = "take_cup" if _deliver_mode != "" else "drink"      # a cup is already waiting, she just has some
				elif cup and m.start_brew():
					_chore_step = "wait_brew"
				else:
					_chore_step = "leave"
				_chore_t = 0.0
		"wait_brew":
			_idle_anim = "Idle"
			if not m or not m.is_brewing or _chore_t > BREW_WAIT_MAX:
				_drink_cup = m.cup_on_tray() if m else null
				_chore_step = "take_cup" if _deliver_mode != "" else "drink"
				_chore_t = 0.0
		"drink":
			_idle_anim = "Tired"
			if _drink_cup and is_instance_valid(_drink_cup) and not _drink_cup.is_held() and _drink_cup.liquid_kind == "coffee":
				_drink_cup.set_liquid("coffee", _drink_cup.liquid_level - 0.07 * delta)
			if _chore_t > 6.5:
				_idle_anim = "Idle"
				_chore_step = "leave"
				_chore_t = 0.0
		"take_cup":
			var tc := m.cup_on_tray() if m else null
			if tc and _chore_t > 0.6:
				_carry(tc)
				_chore_step = "after_pickup"
				_chore_t = 0.0
			elif not tc:
				_deliver_mode = ""
				_chore_step = "leave"
		"fridge_open":
			var fh0 := _fridge()
			var ferr0 := _face(fh0.global_position, delta) if fh0 else 0.0
			rotation.y += clampf(ferr0, -2.2 * delta, 2.2 * delta)
			if fh0 and _chore_t < 0.05 and not fh0.get("is_open"):
				fh0.call("interact")
			elif _chore_t > 1.4:
				_chore_step = "pickup"
				_chore_t = 0.0
		"pickup":
			var it := _bring_item
			if not it or not is_instance_valid(it) or bool(it.call("is_held")):
				_result_note = "the item was gone before I could pick it up"
				_finish_chore()
			else:
				var perr := _face(it.global_position, delta)
				rotation.y += clampf(perr, -2.4 * delta, 2.4 * delta)
				if _chore_t > 0.8 and (absf(perr) < 0.25 or _chore_t > 2.5):
					_carry(it)
					if _fridge_item and _fridge() and _fridge().get("is_open"):
						_fridge().call("interact")
					_chore_step = "after_pickup"
					_chore_t = 0.0
		"after_pickup":
			if _deliver_mode == "table":
				_table_spot = find_table_spot()
				if not _table_spot.is_empty():
					_begin_goto([_table_spot["stand"]], "place")
					return 0.0
				_deliver_mode = "hand"
			_begin_goto(place_points("me_close"), "deliver")
		"deliver":
			_offering = true
			_look_at_player_flat(delta)
			if not _carried or not is_instance_valid(_carried):
				_result_note = "the player took it from my hands"
				_finish_chore()
			elif _chore_t > 30.0:
				_result_note = "the player didn't take it, so I set it down"
				_finish_chore()
		"place":
			_offering = true
			var sp: Vector3 = _table_spot["pos"]
			var terr := _face(sp, delta)
			rotation.y += clampf(terr, -2.4 * delta, 2.4 * delta)
			if _chore_t > 0.9:
				_release_carried(sp, "main")
				_result_note = "put it down on the %s near the player" % str(_table_spot.get("what", "table"))
				_offering = false
				_chore_step = "finish_place"
				_chore_t = 0.0
		"finish_place":
			if _chore_t > 0.7:
				_finish_chore()
		"sit_turn":
			var fwd: Vector3 = _sit_slot["fwd"]
			var want_yaw := atan2(-fwd.x, -fwd.z)
			var yerr := angle_difference(rotation.y, want_yaw)
			rotation.y += clampf(yerr, -2.6 * delta, 2.6 * delta)
			if absf(yerr) < 0.08 or _chore_t > 2.0:
				rotation.y = want_yaw
				_begin_sit_down()
				_result_note = "sat down on the %s" % str(_sit_slot.get("label", "seat"))
				_finish_chore()
				_idle_anim = "Idle" if is_lying() else "SitIdle"
		"music_press":
			var rec := get_tree().root.find_child("CassetteRecorder", true, false)
			if rec:
				var merr := _face(rec.global_position, delta)
				rotation.y += clampf(merr, -2.4 * delta, 2.4 * delta)
			if _chore_t > 1.1:
				_result_note = _press_music(rec)
				_chore_step = "music_done"
				_chore_t = 0.0
		"music_done":
			if _chore_t > 0.8:
				_finish_chore()
		"face_fridge":
			var fh := _fridge()
			var ferr := _face(fh.global_position, delta) if fh else 0.0
			rotation.y += clampf(ferr, -2.2 * delta, 2.2 * delta)
			if absf(ferr) < 0.1 or _chore_t > 1.6:
				_chore_step = "open_fridge"
				_chore_t = 0.0
		"open_fridge":
			var fh2 := _fridge()
			if not fh2:
				_chore_step = "leave"
			elif _chore_t < 0.05:
				if not fh2.get("is_open"):
					fh2.call("interact")
			elif _chore_t > 1.3:
				_snack = _find_snack()
				_chore_step = "grab" if _snack else "close_fridge"
				_chore_t = 0.0
		"grab":
			_idle_anim = "Idle"
			if _snack and is_instance_valid(_snack) and _chore_t > 0.5:
				_snack.visible = false      # in her hands
				_chore_step = "enjoy"
				_chore_t = 0.0
			elif not _snack or not is_instance_valid(_snack):
				_chore_step = "close_fridge"
				_chore_t = 0.0
		"enjoy":
			_idle_anim = "Tired"
			if _chore_t > 4.5:
				_idle_anim = "Idle"
				if _snack and is_instance_valid(_snack):
					if _snack.action_mode == "eat":
						_snack.queue_free()                      # eaten
					else:
						_snack.liquid_level = maxf(_snack.liquid_level - 0.34, 0.0)   # a few sips, then back on the shelf
						_snack.visible = true
				_snack = null
				_chore_step = "close_fridge"
				_chore_t = 0.0
		"close_fridge":
			var fh3 := _fridge()
			if _chore_t < 0.05:
				if fh3 and fh3.get("is_open"):
					fh3.call("interact")
			elif _chore_t > 1.2:
				_chore_step = "leave"
				_chore_t = 0.0
		"leave":
			if _chore == "snack" and global_position.x < -6.9:
				_go(_fridge_way_back(), "open_door_out")   # back around the island first
			else:
				_go([DOOR_KITCHEN], "open_door_out")
		"open_door_out":
			if _chore_t < 0.05:
				_open_door()
			elif _chore_t > 0.6:
				_go([DOOR_PASS, DOOR_HALL], "close_door_out")
		"close_door_out":
			if _chore_t < 0.05:
				_close_door()
			elif _chore_t > 0.5:
				if _goto_active:
					_go(_goto_pts, "arrive")
				else:
					_finish_chore()
		"arrive":
			_goto_active = false
			if _goto_next != "":
				_chore_step = _goto_next
				_goto_next = ""
				_chore_t = 0.0
			else:
				_finish_chore()
		_:
			_finish_chore()
	return 0.0


func _setup_skirt_shader() -> void:
	var mi := _model.find_child("Skirt_0", true, false) as MeshInstance3D
	if not mi:
		return
	var src := mi.mesh.surface_get_material(0) as StandardMaterial3D
	_skirt_mat = ShaderMaterial.new()
	_skirt_mat.shader = Shader.new()
	_skirt_mat.shader.code = SKIRT_SHADER
	if src and src.albedo_texture:
		_skirt_mat.set_shader_parameter("tex", src.albedo_texture)
	mi.set_surface_override_material(0, _skirt_mat)


func _update_skirt_shader() -> void:
	if not _skirt_mat:
		return
	var hip := _bone_world_pos("Hips")
	_skirt_mat.set_shader_parameter("hip_a", hip + Vector3(0.0, 0.07, 0.0))
	_skirt_mat.set_shader_parameter("hip_b", hip - Vector3(0.0, 0.13, 0.0))
	_skirt_mat.set_shader_parameter("l_a", _bone_world_pos("Left leg"))
	_skirt_mat.set_shader_parameter("l_b", _bone_world_pos("Left knee"))
	_skirt_mat.set_shader_parameter("r_a", _bone_world_pos("Right leg"))
	_skirt_mat.set_shader_parameter("r_b", _bone_world_pos("Right knee"))
	_skirt_mat.set_shader_parameter("waist_y", hip.y + 0.07)
	_skirt_mat.set_shader_parameter("hip_c", hip)
	_skirt_mat.set_shader_parameter("sit", smoothstep(0.0, 1.0, _sit_w))
	_skirt_mat.set_shader_parameter("back_dir", global_transform.basis.z.normalized())



func _setup_sweater_shader() -> void:
	var mi := _model.find_child("Sweater_1", true, false) as MeshInstance3D
	if not mi:
		return
	var src := mi.mesh.surface_get_material(0) as StandardMaterial3D
	_sweater_mat = ShaderMaterial.new()
	_sweater_mat.shader = Shader.new()
	_sweater_mat.shader.code = SWEATER_SHADER
	if src and src.albedo_texture:
		_sweater_mat.set_shader_parameter("tex", src.albedo_texture)
	mi.set_surface_override_material(0, _sweater_mat)


func _update_sweater_shader() -> void:
	if not _sweater_mat:
		return
	var f := -global_transform.basis.z.normalized()
	var r := global_transform.basis.x.normalized()
	var c := _bone_world_pos("Chest") + f * BUST_FWD + Vector3(0.0, BUST_UP, 0.0)
	_sweater_mat.set_shader_parameter("bust_l", c - r * BUST_SIDE)
	_sweater_mat.set_shader_parameter("bust_r", c + r * BUST_SIDE)
	_sweater_mat.set_shader_parameter("fwd", f)




# Hair ties: the skinned export has no scrunchy mesh, so each ponytail root bone carries one,
# ring axis aligned along the tail so it wraps the hair.
func _attach_scrunchies() -> void:
	if not _skel:
		return
	for side in ["L", "R"]:
		var root := _skel.find_bone("Tail 1 " + side)
		var nxt := _skel.find_bone("Tail 2 " + side)
		if root < 0 or nxt < 0:
			continue
		var att := BoneAttachment3D.new()
		att.bone_name = "Tail 1 " + side
		_skel.add_child(att)
		var tie := SCRUNCHY_GLB.instantiate() as Node3D
		# ring axis runs along the tail so the ruffle wraps the hair root
		var along := _skel.get_bone_rest(nxt).origin.normalized()
		tie.basis = Basis(Quaternion(Vector3.BACK, along)).scaled(Vector3.ONE * SCRUNCHY_SCALE)
		tie.position = along * SCRUNCHY_SLIDE
		att.add_child(tie)


func _setup_hair_shader() -> void:
	var mi := _model.find_child("Hair_1", true, false) as MeshInstance3D
	if not mi:
		return
	var src := mi.mesh.surface_get_material(0) as StandardMaterial3D
	_hair_mat = ShaderMaterial.new()
	_hair_mat.shader = Shader.new()
	_hair_mat.shader.code = HAIR_SHADER
	if src and src.albedo_texture:
		_hair_mat.set_shader_parameter("tex", src.albedo_texture)
	mi.set_surface_override_material(0, _hair_mat)


func _update_hair_shader() -> void:
	if not _hair_mat:
		return
	_hair_mat.set_shader_parameter("hips", _bone_world_pos("Hips"))
	_hair_mat.set_shader_parameter("chest", _bone_world_pos("Chest"))
	_hair_mat.set_shader_parameter("neck", _bone_world_pos("Neck2"))
	_hair_mat.set_shader_parameter("l_sh", _bone_world_pos("Left arm"))
	_hair_mat.set_shader_parameter("l_el", _bone_world_pos("Left elbow"))
	_hair_mat.set_shader_parameter("r_sh", _bone_world_pos("Right arm"))
	_hair_mat.set_shader_parameter("r_el", _bone_world_pos("Right elbow"))
	_hair_mat.set_shader_parameter("fwd", -global_transform.basis.z.normalized())


func _on_mixer_applied() -> void:
	_apply_carry_pose()
	_apply_sit_pose()
	_update_carried()
	if not preview and not is_lying():
		_apply_player_gaze(_last_dt)
	_update_cloth_physics(_last_dt)
	_update_skirt_shader()
	_update_sweater_shader()
	_update_hair_shader()


func _update_facial_expressions(delta: float) -> void:
	if not _head_mesh:
		return
	_blink_timer -= delta
	if _blink_timer <= 0.0:
		_blink_timer = randf_range(2.6, 4.8)
		_blink_amt = 1.0
	_blink_amt = maxf(0.0, _blink_amt - delta * 6.5)

	var target := {
		"Blink": sin(clampf(_blink_amt, 0.0, 1.0) * PI),
		"CozyBlink": 0.0,
		"EyesSquints": 0.0,
		"SmileSmall": 0.24,
		"EyeBrowsDown": 0.0,
	}
	_emote_left = maxf(_emote_left - delta, 0.0)
	if _emote != "" and _emote != "neutral" and _emote_left > 0.0:
		target["SmileSmall"] = 0.0
		for k in (EMOTES[_emote] as Dictionary):
			target[k] = EMOTES[_emote][k]
	# lip-sync: open and round the mouth with the loudness of her voice
	var talk := clampf(talk_amp, 0.0, 1.0)
	if talk > 0.02:
		var flap := 0.55 + 0.45 * sin(_anim_t * 17.0)
		target["A"] = talk * 0.95 * flap
		target["O"] = float(target.get("O", 0.0)) + talk * 0.4 * (1.0 - flap)
		target["SmileSmall"] = float(target["SmileSmall"]) * 0.5

	var keys := {}
	for k in target:
		keys[k] = true
	for k in _bs_cur:
		keys[k] = true
	for k in keys:
		var idx: int = _bs_idx.get(k, -1)
		if idx < 0:
			idx = _head_mesh.find_blend_shape_by_name(k)
			_bs_idx[k] = idx
		if idx < 0:
			continue
		var want := float(target.get(k, 0.0))
		var rate := 30.0 if (k == "A" or k == "O" or k == "Blink") else 7.0
		var cur := lerpf(float(_bs_cur.get(k, 0.0)), want, minf(1.0, rate * delta))
		_bs_cur[k] = cur
		_head_mesh.set_blend_shape_value(idx, cur)



# ── carrying ────────────────────────────────────────────────────────────────

func _room_of(x: float) -> String:
	if x < -5.2: return "kitchen"
	if x < 4.2: return "main"
	if x < 11.1: return "bedroom"
	return "bathroom"


func _carry(item: Node3D) -> void:
	_carried = item
	item.set("freeze", true)    # stays targetable: the player takes it by pressing E on it, like any prop


func carrying_label() -> String:
	return str(_carried.get("prop_label")) if _carried and is_instance_valid(_carried) else ""


func _release_carried(pos: Vector3, room: String) -> void:
	var it := _carried
	_carried = null
	if not it or not is_instance_valid(it):
		return
	var half_y: float = float(it.call("get_flat_half_height"))
	var yaw := rotation.y
	var xf := Transform3D(it.call("get_flat_basis", yaw), pos + Vector3(0.0, half_y + 0.012, 0.0))
	it.call("drop_at", xf, Vector3.ZERO, room if room != "" else _room_of(pos.x))


func _update_carried() -> void:
	if not _carried:
		return
	if not is_instance_valid(_carried) or bool(_carried.call("is_held")):
		_carried = null          # the player took it
		_offering = false
		return
	_carried.set("freeze", true)
	var fwd := -global_transform.basis.z
	var mid: Vector3
	if _bones.has("Left wrist") and _bones.has("Right wrist"):
		mid = (_bone_world_pos("Left wrist") + _bone_world_pos("Right wrist")) * 0.5
	else:
		mid = _bone_world_pos("Hips") + fwd * 0.35 + Vector3.UP * 0.15
	var half_y := float(_carried.call("get_flat_half_height"))
	_carried.global_transform = Transform3D(_carried.call("get_flat_basis", rotation.y), mid + Vector3.UP * (half_y - 0.01) + fwd * 0.02)


# Rotate a bone about an axis given in skeleton space (works whatever the bone's own axes are).
func _rot_skel(bone: String, axis: Vector3, angle: float) -> void:
	var idx: int = _bones.get(bone, -1)
	if idx < 0:
		return
	var g := _skel.get_bone_global_pose(idx)
	var pb := _skel.get_bone_parent(idx)
	var pg := _skel.get_bone_global_pose(pb).basis if pb >= 0 else Basis.IDENTITY
	var ng := Basis(axis, angle) * g.basis
	_skel.set_bone_pose_rotation(idx, (pg.inverse() * ng).get_rotation_quaternion())


func _sit_style() -> String:
	return str(_sit_slot.get("style", "lounge")) if _sit_state != "" else "lounge"


# Point a bone at a world direction: thigh -> knee, shin -> ankle (blended by w).
func _aim_bone(bone: String, child: String, dir_world: Vector3, w: float) -> void:
	var i: int = _bones.get(bone, -1)
	var c: int = _bones.get(child, -1)
	if i < 0 or c < 0 or w < 0.001:
		return
	var cur := (_skel.get_bone_global_pose(c).origin - _skel.get_bone_global_pose(i).origin).normalized()
	var want := (_skel.global_transform.basis.inverse() * dir_world).normalized()
	var ang := cur.angle_to(want)
	var axis := cur.cross(want)
	if axis.length() < 1e-4 or ang < 1e-3:
		return
	_rot_skel(bone, axis.normalized(), ang * w)


# Seated pose by furniture: sofas/armchairs keep the clip's relaxed legs; chairs, benches and stools put the
# thighs level and the shins straight down with the feet flat; stools also lean her slightly forward.
func _apply_sit_pose() -> void:
	_reach_w = move_toward(_reach_w, 1.0 if _reaching else 0.0, _last_dt * 3.0)
	var in_bed := _skel != null and is_lying()
	var lying := in_bed and _lie_w > 0.001
	if lying:
		var ax := (_skel.global_transform.basis.inverse() * global_transform.basis.x).normalized()
		_rot_skel("Hips", ax, deg_to_rad(90.0) * smoothstep(0.0, 1.0, _lie_w))
	if _skel and _reach_w > 0.01:       # leaning over the bed with one arm out to the blanket
		var rw := smoothstep(0.0, 1.0, _reach_w)
		if not lying:
			var ax2 := (_skel.global_transform.basis.inverse() * global_transform.basis.x).normalized()
			_rot_skel("Spine", ax2, -deg_to_rad(20.0) * rw)
			_rot_skel("Chest", ax2, -deg_to_rad(12.0) * rw)
		_aim_bone("Right arm", "Right elbow", (_reach_pt - _bone_world_pos("Right arm")).normalized(), rw)
		_aim_bone("Right elbow", "Right wrist", (_reach_pt - _bone_world_pos("Right elbow")).normalized(), rw)
	if in_bed:
		# legs: level over the bed edge, then swung up onto the mattress as she lies back
		var leg_w := _edge_w * (1.0 - smoothstep(0.75, 1.0, _lie_w))
		if leg_w > 0.01:
			var t := smoothstep(0.05, 0.95, _lie_w)
			for side in ["Left", "Right"]:
				var sgn := 1.0 if side == "Left" else -1.0
				var out := _edge_out.rotated(Vector3.UP, sgn * deg_to_rad(8.0) * (1.0 - t))
				var d := (out.slerp(Vector3(0.0, 0.0, 1.0), t) + Vector3.UP * 0.35 * sin(t * PI)).normalized()
				_aim_bone(side + " leg", side + " knee", (d + Vector3.DOWN * 0.06 * (1.0 - t)).normalized(), leg_w)
				_aim_bone(side + " knee", side + " ankle", (Vector3.DOWN + out * 0.12).normalized().slerp(d, t), leg_w)
		return
	if not _skel or _sit_w < 0.01 or _sit_state == "":
		return
	var w := smoothstep(0.0, 1.0, _sit_w)
	var fwd: Vector3 = _sit_slot["fwd"]
	var spread := deg_to_rad(5.0 if _sit_style() == "chair" else 8.0)
	var perched := _sit_style() == "stool"
	var lounge := _sit_style() == "lounge"      # sofas: feet a little forward of the knees, relaxed back
	for side in ["Left", "Right"]:
		var sgn := 1.0 if side == "Left" else -1.0
		var out := fwd.rotated(Vector3.UP, sgn * spread)
		_aim_bone(side + " leg", side + " knee", (out + Vector3.DOWN * 0.06).normalized(), w)
		_aim_bone(side + " knee", side + " ankle", (Vector3.DOWN + out * (0.38 if lounge else 0.12)).normalized(), w)
		_aim_bone(side + " ankle", side + " toe", (out + Vector3.DOWN * 0.25).normalized(), w)
	if perched or lounge:
		var axis := (_skel.global_transform.basis.inverse() * fwd.cross(Vector3.UP)).normalized()
		var lean := -9.0 if perched else 4.0     # negative = forward
		_rot_skel("Spine", axis, deg_to_rad(lean) * w)
		_rot_skel("Chest", axis, deg_to_rad(lean * 0.5) * w)


func _apply_carry_pose() -> void:
	if not _skel:
		return
	var want := 1.0 if (_carried != null or _offering) else 0.0
	_carry_w = move_toward(_carry_w, want, 2.6 * _last_dt)
	_offer_w = move_toward(_offer_w, 1.0 if _offering else 0.0, 2.6 * _last_dt)
	if _carry_w < 0.01:
		return
	var cw := smoothstep(0.0, 1.0, _carry_w)
	var ow := smoothstep(0.0, 1.0, _offer_w)
	var arm := deg_to_rad(lerpf(CARRY_ARM_DEG, OFFER_ARM_DEG, ow)) * cw
	var elb := deg_to_rad(lerpf(CARRY_ELBOW_DEG, OFFER_ELBOW_DEG, ow)) * cw
	for side in ["Left", "Right"]:
		_rot_skel(side + " arm", Vector3.RIGHT, arm)
		_rot_skel(side + " arm", Vector3.UP, (CARRY_IN_DEG if side == "Left" else -CARRY_IN_DEG) * cw * PI / 180.0)
		_rot_skel(side + " elbow", Vector3.RIGHT, elb)


func _look_at_player_flat(delta: float) -> void:
	var pl := get_tree().get_first_node_in_group("player") as Node3D
	if pl:
		rotation.y += clampf(_face(pl.global_position, delta), -2.4 * delta, 2.4 * delta)


# ── finding room to stand / put things ──────────────────────────────────────

func _free_at(p: Vector3) -> bool:
	var space := get_world_3d().direct_space_state
	var cap := CapsuleShape3D.new()
	cap.radius = 0.28
	cap.height = 1.5
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = cap
	q.collision_mask = 1
	q.exclude = [get_rid()]
	q.transform = Transform3D(Basis(), Vector3(p.x, 0.85, p.z))
	return space.intersect_shape(q, 1).is_empty()


# A floor spot around `center` where she fits, nearest to `from`.
func _free_ring_point(center: Vector3, radii: Array, from: Vector3) -> Vector3:
	var best := Vector3(center.x, 0.0, center.z)
	var best_d := 1e9
	for r in radii:
		for k in range(12):
			var a := TAU * float(k) / 12.0
			var p := Vector3(center.x + cos(a) * float(r), 0.0, center.z + sin(a) * float(r))
			if _free_at(p):
				var d := p.distance_to(from)
				if d < best_d:
					best_d = d
					best = p
		if best_d < 1e8:
			break
	return best


# A table, counter or dresser top near the player where something can be put down: {pos, stand, what}.
func find_table_spot() -> Dictionary:
	var pl := get_tree().get_first_node_in_group("player") as Node3D
	if not pl:
		return {}
	var space := get_world_3d().direct_space_state
	var cam := pl.get("camera") as Camera3D
	var fwd := -cam.global_transform.basis.z if cam else -pl.global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length() > 0.01 else Vector3.FORWARD
	var props: Array = []
	for n in get_tree().root.find_children("*", "RigidBody3D", true, false):
		if n.has_method("get_flat_half_height"):
			props.append(n)
	var origin := pl.global_position
	var best := {}
	var best_score := 1e9
	for r in [0.9, 1.25, 1.6, 2.0, 2.5]:
		for deg in [0, 30, -30, 65, -65, 100, -100, 140, -140, 180]:
			var p := origin + fwd.rotated(Vector3.UP, deg_to_rad(float(deg))) * float(r)
			var q := PhysicsRayQueryParameters3D.create(Vector3(p.x, 1.5, p.z), Vector3(p.x, 0.3, p.z), 1 | 8)
			q.exclude = [get_rid()]
			var h := space.intersect_ray(q)
			if h.is_empty() or (h["normal"] as Vector3).y < 0.9:
				continue
			var y: float = (h["position"] as Vector3).y
			if y < 0.55 or y > 1.15:
				continue
			var on_seat := false
			for sz in get_tree().get_nodes_in_group("seats"):
				if sz.call("covers", Vector3(p.x, y, p.z), 0.3):
					on_seat = true
					break
			if on_seat:
				continue
			var crowded := false
			for pr in props:
				var d2 := Vector2(pr.global_position.x - p.x, pr.global_position.z - p.z).length()
				if d2 < 0.17 and absf(pr.global_position.y - y) < 0.4:
					crowded = true
					break
			if crowded:
				continue
			var stand := _free_ring_point(Vector3(p.x, 0.0, p.z), [0.6, 0.8, 1.0], origin)
			if not _free_at(stand):
				continue
			var score := float(r) + absf(float(deg)) * 0.004
			if score < best_score:
				best_score = score
				var nm := str((h["collider"] as Node).get_parent().name) if (h["collider"] as Node).get_parent() else "table"
				best = {"pos": h["position"], "stand": stand, "what": _nice_surface(nm, y)}
	return best


func _nice_surface(node_name: String, y: float) -> String:
	var n := node_name.to_lower()
	if "table" in n: return "table"
	if "tumb" in n or "dresser" in n or "chest" in n: return "dresser"
	if "kitchen" in n or "headset" in n or "island" in n or y > 0.88: return "counter"
	return "table"


# ── bringing things ─────────────────────────────────────────────────────────

func start_bring(item: Node3D, mode: String) -> bool:
	if _chore != "" or not item or not is_instance_valid(item):
		return false
	_chore = "bring"
	_chore_total = 0.0
	_door_mine = false
	_bring_item = item
	_deliver_mode = mode
	_result_note = ""
	_fridge_item = str(item.get_meta("home", "")) == "fridge"
	if _fridge_item:
		_begin_goto(FRIDGE_WAY + [FRIDGE_SPOT], "fridge_open")
	else:
		_begin_goto([_free_ring_point(item.global_position, [0.55, 0.75, 0.95], global_position)], "pickup")
	return true


# ── music ───────────────────────────────────────────────────────────────────

func start_music(action: String, track: String) -> bool:
	var rec := get_tree().root.find_child("CassetteRecorder", true, false)
	if _chore != "" or not rec:
		return false
	_chore = "music"
	_chore_total = 0.0
	_door_mine = false
	_music_action = action
	_music_track = track
	_result_note = ""
	_begin_goto([_free_ring_point(rec.global_position, [0.7, 0.9, 1.15], global_position)], "music_press")
	return true


func _press_music(rec: Node) -> String:
	if not rec:
		return "the music player is gone"
	var titles: Array = rec.call("track_titles")
	match _music_action:
		"next":
			rec.call("next_track")
		"previous":
			rec.call("prev_track")
		"pause", "stop":
			if bool(rec.call("is_playing")):
				rec.call("toggle_play_pause")
			return "paused the music"
		_:
			var want := _music_track.to_lower().strip_edges()
			var idx := -1
			if want != "":
				for i in range(titles.size()):
					if str(titles[i]).to_lower().contains(want):
						idx = i
						break
			if idx >= 0:
				rec.call("play_index", idx)
			elif not bool(rec.call("is_playing")):
				rec.call("toggle_play_pause")
	return "now playing \"%s\"" % str(rec.call("current_title"))



# ── sitting ─────────────────────────────────────────────────────────────────

func _sit_model_yaw(delta: float) -> void:
	if is_lying():
		_sit_w = _edge_w * (1.0 - smoothstep(0.0, 1.0, _lie_w))   # skirt and legs follow the perched pose
		if _model:
			_model.rotation.y = PI
		return
	var seated := (_sit_state == "sitting_down" or _sit_state == "sitting") and not is_lying()
	_sit_w = move_toward(_sit_w, 1.0 if seated else 0.0, 1.7 * delta)
	if _model:
		_model.rotation.y = PI + deg_to_rad(SIT_YAW_OFFSET_DEG) * smoothstep(0.0, 1.0, _sit_w)


# Her body as capsules for the blanket cloth to drape over (empty unless she is flat on the bed).
func lie_capsules() -> Array:
	if not is_lying() or _lie_w < 0.85:
		return []
	var hips := _bone_world_pos("Hips")
	var ank := (_bone_world_pos("Left ankle") + _bone_world_pos("Right ankle")) * 0.5
	return [[_bone_world_pos("Chest"), hips, 0.17], [hips, ank, 0.14]]


func _bb() -> BlanketProp:
	return get_tree().get_first_node_in_group("blanket") as BlanketProp


func _drop_grab() -> void:
	var bb := _bb()
	if bb and _bb_held:
		bb.unpin()
	_bb_held = false
	_reaching = false


# One smooth drag of the held blanket edge along waypoints over secs; true once it is finished.
func _drag(bb: BlanketProp, pts: Array, t: float, secs: float) -> bool:
	var u := clampf(t / secs, 0.0, 1.0)
	var f := smoothstep(0.0, 1.0, u) * float(pts.size() - 1)
	var i := mini(int(f), pts.size() - 2)
	var tgt: Vector3 = (pts[i] as Vector3).lerp(pts[i + 1], f - float(i))
	bb.pin_move(tgt)
	_reach_pt = tgt + Vector3(clampf(global_position.x - tgt.x, -0.7, 0.7), 0.0, 0.0)   # the hand is on the edge nearest her
	return u >= 1.0


func is_lying() -> bool:
	return _sit_state != "" and str(_sit_slot.get("style", "")) == "lie"


func is_sitting() -> bool:
	return _sit_state != ""


func _sit_tick(delta: float) -> void:
	_sit_t += delta
	velocity = Vector3.ZERO
	_speed = 0.0
	_walk_blend = 0.0
	if is_lying():
		_lie_tick(delta)
		return
	var seat: Vector3 = _sit_slot["pos"]
	var fwd: Vector3 = _sit_slot["fwd"]
	var root_seat := Vector3(seat.x, clampf(seat.y - 0.5, -0.12, 0.05 if _sit_style() == "lounge" else 0.3), seat.z) - fwd * 0.04
	match _sit_state:
		"sitting_down":
			var u := smoothstep(0.0, 1.0, clampf(_sit_t / 1.35, 0.0, 1.0))
			global_position = _sit_from.lerp(root_seat, u)
			if _sit_t >= 1.35:
				_sit_state = "sitting"
				_sit_t = 0.0
		"sitting":
			global_position = root_seat
			_idle_timer = 1e6          # no wandering while seated
			_chore_cd = maxf(_chore_cd, 30.0)
		"standing":
			var stand: Vector3 = _sit_slot["stand"]
			var u2 := smoothstep(0.0, 1.0, clampf(_sit_t / 1.15, 0.0, 1.0))
			global_position = root_seat.lerp(Vector3(stand.x, 0.0, stand.z), u2)
			if _sit_t >= 1.15:
				_finish_stand()


func _finish_stand() -> void:
	_sit_state = ""
	_lie_w = 0.0
	_edge_w = 0.0
	_edge_cap = false
	_lie_phase = ""
	_lie_off = Vector3.ZERO
	_idle_anim = "Idle"
	_idle_timer = randf_range(3.0, 6.0)
	if _anim and _anim.has_animation("Idle"):
		_anim.play("Idle", 0.6)
	if _deferred.is_valid():
		var pending := _deferred
		_deferred = Callable()
		pending.call_deferred()


# Lying on the bed: the whole body is tipped onto its back about the hips (see _apply_sit_pose); here we only
# move the hips onto the mattress and back off again.
func _bed_geom(spot: Vector3, stand: Vector3) -> void:
	var side := signf(stand.x - spot.x)
	if side == 0.0:
		side = -1.0
	_edge_out = Vector3(side, 0.0, 0.0)
	var ex := 6.80 if side < 0.0 else 8.49
	_edge_h = Vector3(ex - side * 0.17, 0.66, stand.z)


func _put_hips(h: Vector3) -> void:
	global_position += h - _bone_world_pos("Hips")


# Going to bed like a person: stand beside it, move the blanket off, sit on the edge, swing the legs up while leaning
# back, wriggle into place, then pull the blanket over herself. Getting up runs the same way backwards. Her hips are
# steered from one resting place to the next (never straight through the mattress).
func _lie_tick(delta: float) -> void:
	var spot: Vector3 = _sit_slot["pos"]
	var stand: Vector3 = _sit_slot["stand"]
	var fwd: Vector3 = _sit_slot["fwd"]
	var yaw_lie := atan2(-fwd.x, -fwd.z)
	var yaw_out := atan2(-_edge_out.x, -_edge_out.z)
	var lie_h := Vector3(spot.x, spot.y + 0.13, spot.z) + _lie_off
	match _sit_state:
		"sitting_down":
			match _lie_phase:
				"uncover":
					_uncover_tick(delta, spot, stand)
				"sit":
					var u := smoothstep(0.0, 1.0, clampf(_sit_t / 1.6, 0.0, 1.0))
					_edge_w = u
					rotation.y = lerp_angle(_yaw_a, yaw_out, smoothstep(0.0, 1.0, clampf(_sit_t / 1.1, 0.0, 1.0)))
					_put_hips(_hips_a.lerp(_edge_h, u))
					if _sit_t >= 2.2:
						_lie_phase = "swing"
						_sit_t = 0.0
				_:
					var u2 := smoothstep(0.0, 1.0, clampf(_sit_t / 2.3, 0.0, 1.0))
					_lie_w = u2
					_edge_w = 1.0
					rotation.y = lerp_angle(yaw_out, yaw_lie, u2)
					_put_hips(_edge_h.lerp(lie_h, u2))
					if _sit_t >= 2.3:
						_sit_state = "sitting"
						_sit_t = 0.0
						_lie_phase = "adjust"
						_lie_t = 0.0
		"sitting":
			_lie_w = 1.0
			rotation.y = yaw_lie + _yaw_wob
			_put_hips(lie_h)
			_idle_timer = 1e6
			_chore_cd = maxf(_chore_cd, 30.0)
			match _lie_phase:
				"adjust":
					_lie_t += delta
					var ua := clampf(_lie_t / 1.8, 0.0, 1.0)
					_lie_off = Vector3(-_edge_out.x * 0.05, 0.0, 0.0) * smoothstep(0.0, 1.0, ua)
					_yaw_wob = deg_to_rad(5.0) * sin(ua * TAU) * (1.0 - ua)
					if _lie_t >= 2.2:
						_yaw_wob = 0.0
						var bb := _bb()
						_lie_phase = "cover" if (bb and (bb.on_bed() or bb.node_near(spot).distance_to(spot) < 2.5)) else ""
						_lie_t = 0.0
				"cover":
					_cover_tick(delta, spot)
				_:
					_bed_watch(delta)
		"standing":
			_drop_grab()
			if _sit_t < 1.8:
				var u3 := smoothstep(0.0, 1.0, _sit_t / 1.8)
				_lie_w = 1.0 - u3
				_edge_w = 1.0
				rotation.y = lerp_angle(yaw_lie, yaw_out, u3)
				_put_hips(lie_h.lerp(_edge_h, u3))
			else:
				if not _edge_cap:
					_edge_cap = true
					_edge_root = global_position
					_lie_w = 0.0
				var u4 := smoothstep(0.0, 1.0, clampf((_sit_t - 1.8) / 1.3, 0.0, 1.0))
				_edge_w = 1.0 - u4
				global_position = _edge_root.lerp(Vector3(stand.x, 0.0, stand.z), u4)
				if _sit_t >= 3.1:
					_finish_stand()


# Standing beside the bed she takes the blanket's top edge and drags it down over the foot of the bed.
func _uncover_tick(delta: float, spot: Vector3, stand: Vector3) -> void:
	var bb := _bb()
	if bb == null:
		_lie_phase = "sit"
		_sit_t = 0.0
		_hips_a = _bone_world_pos("Hips")
		_yaw_a = rotation.y
		return
	_lie_t += delta
	rotation.y += clampf(_face(Vector3(spot.x, 0.0, spot.z), delta), -3.0 * delta, 3.0 * delta)
	if _lie_t < 0.7:
		_reaching = true
		_reach_pt = Vector3(7.67, 0.7, spot.z - 0.7)
	elif _lie_t < 2.9:
		if not _bb_held:
			_bb_gp = bb.pin_row(0)
			_bb_held = true
		_drag(bb, [_bb_gp, _bb_gp + Vector3(0.0, 0.5, 0.9), Vector3(7.67, 0.75, -0.85)], _lie_t - 0.7, 2.2)
	else:
		_drop_grab()
		if _lie_t > 3.6:
			_lie_phase = "sit"
			_sit_t = 0.0
			_hips_a = _bone_world_pos("Hips")
			_yaw_a = rotation.y


# Lying down she grabs the top edge of the blanket and pulls it up over her body to the chest.
func _cover_tick(delta: float, spot: Vector3) -> void:
	var bb := _bb()
	if bb == null:
		_lie_phase = ""
		return
	_lie_t += delta
	if _lie_t < 0.6:
		_reaching = false
	elif _lie_t < 3.4:
		_reaching = true
		if not _bb_held:
			_bb_gp = bb.pin_row(0)
			_bb_held = true
		_drag(bb, [_bb_gp, Vector3(7.67, 1.15, spot.z + 0.9), Vector3(7.67, 0.93, spot.z - 0.2)], _lie_t - 0.6, 2.8)
	else:
		_reaching = false         # the top edge stays tucked at her chest so the blanket cannot slip off
		if _lie_t > 4.6:
			_lie_phase = ""
			_was_covered = true


# Lying in bed: if the player yanks the blanket off her she gets annoyed, then pulls it back up herself.
func _bed_watch(delta: float) -> void:
	_annoy_cd = maxf(0.0, _annoy_cd - delta)
	var bb := _bb()
	if bb == null:
		return
	if bb.is_held_by_player():
		if _bb_held:
			bb.unpin()
			_bb_held = false
		_annoy_t += delta
		if _annoy_t > 0.5 and _was_covered and _annoy_cd <= 0.0:
			_annoy_cd = 20.0
			_was_covered = false
			_pulled = true
			_recover_t = 0.0
			emote("annoyed", 5.0)
			chore_finished.emit("blanket_pulled", "")
		return
	_annoy_t = 0.0
	if _pulled:
		_recover_t += delta
		if _recover_t > 3.5:
			_pulled = false
			_lie_phase = "cover"
			_lie_t = 0.0
	else:
		_was_covered = bb.is_covering(lie_capsules())


# Cushions (and anything else lying on the seat) get shifted aside so she does not sit inside them.
func _clear_seat() -> void:
	var seat: Vector3 = _sit_slot["pos"]
	var fwd: Vector3 = _sit_slot["fwd"]
	var node = _sit_slot.get("node")
	var centre: Vector3 = (node as Node3D).global_position if node is Node3D else seat
	var side := fwd.rotated(Vector3.UP, PI * 0.5)
	if side.dot(centre - seat) < 0.0:
		side = -side                       # shove toward the middle of the sofa, away from its end
	if (centre - seat).length() < 0.2:
		side = fwd.rotated(Vector3.UP, PI * 0.5)
	for n in get_tree().root.find_children("*", "RigidBody3D", true, false):
		if not n.has_method("get_flat_half_height") or n == _carried:
			continue
		if n is ChairProp or n is CoffeeMakerProp or str(n.get("prop_label")).contains("Cloth"):
			continue
		var p: Vector3 = n.global_position
		var rel := Vector2(p.x - seat.x, p.z - seat.z)
		if rel.length() < 0.5 and p.y > seat.y - 0.15 and p.y < seat.y + 0.8:
			n.set("freeze", true)
			n.global_position = p + side * (0.62 - side.dot(p - seat) + 0.12)
			n.global_position.y = p.y


func _begin_sit_down() -> void:
	var lie := str(_sit_slot.get("style", "")) == "lie"
	if not lie:
		_clear_seat()
	_sit_state = "sitting_down"
	_sit_t = 0.0
	_sit_from = global_position
	if lie:
		var bb := _bb()
		_bed_geom(_sit_slot["pos"], _sit_slot["stand"])
		_lie_phase = "uncover" if (bb and bb.on_bed()) else "sit"
		_hips_a = _bone_world_pos("Hips")
		_yaw_a = rotation.y
		_lie_off = Vector3.ZERO
		_edge_w = 0.0
		_edge_cap = false
		_lie_t = 0.0
		_bb_held = false
		_pulled = false
		_was_covered = false
	_idle_anim = "Idle" if lie else "SitIdle"
	var clip := "Idle" if lie else "SitIdle"
	if _anim and _anim.has_animation(clip):
		_anim.play(clip, 0.9)


func stand_up() -> bool:
	if _sit_state != "sitting" and _sit_state != "sitting_down":
		return false
	if is_lying() and _lie_phase in ["uncover", "sit", "swing", "adjust"]:
		return false              # still busy getting into bed
	_sit_state = "standing"
	_sit_t = 0.0
	if _anim and _anim.has_animation("Idle"):
		_anim.play("Idle", 0.5)
	return true


# Walk to the seat's approach point, turn to the sitting direction, then sit down.
func start_sit(slot: Dictionary) -> bool:
	if _chore != "" or _sit_state != "" or slot.is_empty():
		return false
	_chore = "sit"
	_chore_total = 0.0
	_door_mine = false
	_sit_slot = slot
	_result_note = ""
	var stand: Vector3 = slot["stand"]
	if bool(slot.get("chair", false)):
		# in front of a chair is usually the table: approach from whichever side is free and nearest
		var seat: Vector3 = slot["pos"]
		var f2: Vector3 = slot["fwd"]
		var best := Vector3(stand.x, 0.0, stand.z)
		var best_d := 1e9
		for dir in [f2, f2.rotated(Vector3.UP, PI * 0.5), f2.rotated(Vector3.UP, -PI * 0.5), -f2]:
			var c: Vector3 = Vector3(seat.x, 0.0, seat.z) + dir * 0.62
			if _free_at(c) and c.distance_to(global_position) < best_d:
				best_d = c.distance_to(global_position)
				best = c
		_sit_slot["stand"] = best
		stand = best
	_begin_goto([Vector3(stand.x, 0.0, stand.z)], "sit_turn")
	return true


# ── agent hooks (driven by the voice assistant) ─────────────────────────────

func emote(name: String, seconds := 4.0) -> bool:
	if not EMOTES.has(name):
		return false
	_emote = name
	_emote_left = seconds if seconds > 900.0 else clampf(seconds, 0.5, 30.0)
	return true


func play_pose(clip_name: String) -> void:
	_forced_clip = clip_name
	if _forced_clip != "":
		_moving = false
		_speed = 0.0
		if _anim and _anim.has_animation(_forced_clip):
			_anim.play(_forced_clip, 0.35)
	elif _anim and _anim.has_animation(_idle_anim):
		_anim.play(_idle_anim, 0.35)


func current_task() -> String:
	return _chore


func place_points(place: String) -> Array:
	var pl := get_tree().get_first_node_in_group("player") as Node3D
	match place:
		"me_close":
			if not pl:
				return []
			var away2 := global_position - pl.global_position
			away2.y = 0.0
			var dest2 := pl.global_position + (away2.normalized() if away2.length() > 0.1 else Vector3.BACK) * 1.2
			dest2.y = 0.0
			return [dest2]
		"me", "player":
			if not pl:
				return []
			var away := global_position - pl.global_position
			away.y = 0.0
			var dest := pl.global_position + (away.normalized() if away.length() > 0.1 else Vector3.BACK) * 1.4
			dest.y = 0.0
			return [dest]
		"living_room": return [Vector3(-0.3, 0.0, 2.2)]
		"window": return [Vector3(-2.6, 0.0, -2.1)]
		"tv": return [Vector3(2.1, 0.0, -2.2)]
		"couch_side": return [Vector3(2.0, 0.0, 1.6)]
		"kitchen": return [Vector3(-7.4, 0.0, 0.5)]
		"coffee_machine": return [MAKER_SPOT]
		"fridge": return FRIDGE_WAY + [FRIDGE_SPOT]
	return []


# Walk somewhere (through the kitchen door if needed). False if she is busy with another task.
func start_goto(points: Array) -> bool:
	if _chore != "" or points.is_empty():
		return false
	_chore = "goto"
	_chore_total = 0.0
	_door_mine = false
	_begin_goto(points, "")
	return true


# Walk to the last point (through the kitchen door if needed), then continue with step `next` (or finish).
func _begin_goto(points: Array, next: String) -> void:
	var dest: Vector3 = points[points.size() - 1]
	_goto_pts = points.duplicate()
	_goto_next = next
	_goto_active = true
	var here_kitchen := global_position.x < -5.4
	var there_kitchen := dest.x < -5.4
	if there_kitchen and not here_kitchen:
		_go([DOOR_HALL], "open_door_in")
	elif here_kitchen and not there_kitchen:
		var back: Array = _fridge_way_back() if (global_position.x < -6.9 and global_position.z < -0.9) else [DOOR_KITCHEN]
		_go(back, "open_door_out")
	else:
		var pts: Array = points
		if there_kitchen and here_kitchen and dest.z < -0.9 and global_position.z > -0.5 and points.size() == 1:
			pts = FRIDGE_WAY + points   # the passage behind the island
		_go(pts, "arrive")


func cancel_task(quiet := false) -> String:
	var was := _chore
	if was != "":
		_quiet_finish = quiet       # a task the player overrode did not "finish": do not tell the model it did
		_finish_chore()
		_quiet_finish = false
	follow_player = false
	_moving = false
	return was


func _follow_tick() -> void:
	var pl := get_tree().get_first_node_in_group("player") as Node3D
	if not pl:
		return
	var d := Vector2(pl.global_position.x - global_position.x, pl.global_position.z - global_position.z).length()
	if d > 2.8 or (d > 1.0 and (pl.global_position.x < -5.4) != (global_position.x < -5.4)):
		start_goto(place_points("me"))



# In a conversation she walks over to the player instead of talking from across the apartment.
func _come_close_tick(delta: float) -> void:
	_close_cd = maxf(_close_cd - delta, 0.0)
	if _chore != "" or _sit_state != "" or _close_cd > 0.0:
		return
	var pl := get_tree().get_first_node_in_group("player") as Node3D
	if not pl:
		return
	var d := Vector2(pl.global_position.x - global_position.x, pl.global_position.z - global_position.z).length()
	var other_room := (pl.global_position.x < -5.4) != (global_position.x < -5.4)
	if d > 3.4 or (other_room and d > 1.5):
		_close_cd = 5.0
		start_goto(place_points("me_close"))

func _face_player_gently(delta: float) -> void:
	if _sit_state != "":
		return
	var pl := get_tree().get_first_node_in_group("player") as Node3D
	if not pl:
		return
	var err := _face(pl.global_position, delta)
	if absf(err) > 0.3 and global_position.distance_to(pl.global_position) < 6.0:
		rotation.y += clampf(err, -1.8 * delta, 1.8 * delta)


func _apply_player_gaze(delta: float) -> void:
	if not _skel:
		return
	var pl := get_tree().get_first_node_in_group("player") as Node3D
	var want_yaw := _glance_yaw
	var want_pitch := 0.04
	if pl:
		var head_w := _bone_world_pos("Head")
		var tgt := pl.global_position + Vector3(0.0, 0.72, 0.0)
		var to_pl := tgt - head_w
		var d := to_pl.length()
		if d < 3.8 and d > 0.2:
			var local_dir := (_model.global_transform.basis.inverse() * to_pl).normalized()
			if local_dir.z > 0.25:
				want_yaw = clampf(atan2(local_dir.x, local_dir.z), -0.45, 0.45)
				want_pitch = clampf(asin(-clampf(local_dir.y, -0.8, 0.8)), -0.22, 0.22)
	_gaze_yaw = lerpf(_gaze_yaw, want_yaw, minf(1.0, 4.5 * delta))
	_gaze_pitch = lerpf(_gaze_pitch, want_pitch, minf(1.0, 4.5 * delta))

	for bname in ["Head", "Left Eye", "Right Eye"]:
		var bi: int = _bones.get(bname, -1)
		if bi < 0:
			continue
		var fac := 0.72 if bname == "Head" else 0.45
		var pb := _skel.get_bone_parent(bi)
		var pg_b := _skel.get_bone_global_pose(pb).basis if pb >= 0 else Basis.IDENTITY
		var ax_y := (pg_b.inverse() * Vector3.UP).normalized()
		var ax_x := (pg_b.inverse() * Vector3.RIGHT).normalized()
		var cur_q := _skel.get_bone_pose_rotation(bi)
		var gaze_q := Quaternion(ax_y, _gaze_yaw * fac) * Quaternion(ax_x, _gaze_pitch * fac)
		_skel.set_bone_pose_rotation(bi, gaze_q * cur_q)


func _bone_world_pos(bone_name: String) -> Vector3:
	var idx: int = _bones.get(bone_name, -1)
	if idx < 0:
		return global_position
	return _skel.global_transform * _skel.get_bone_global_pose(idx).origin


func _push_capsule(p: Vector3, a: Vector3, b: Vector3, radius: float, outward_ref: Vector3 = Vector3.ZERO) -> Vector3:
	var ab := b - a
	var ab2 := ab.length_squared()
	var t := clampf((p - a).dot(ab) / ab2, 0.0, 1.0) if ab2 > 1e-6 else 0.0
	var closest := a + ab * t
	var diff := p - closest
	var d2 := diff.length_squared()
	if d2 >= radius * radius:
		return p
	var n := diff.normalized() if d2 > 1e-7 else Vector3(0.0, 0.0, 1.0)
	if outward_ref != Vector3.ZERO and n.dot((p - outward_ref).normalized()) < -0.15:
		var out_d := p - outward_ref
		out_d.y = 0.0
		if out_d.length_squared() > 1e-6:
			n = out_d.normalized()
	return closest + n * radius


func _clamped_arc(from_dir: Vector3, to_dir: Vector3, max_rad: float) -> Quaternion:
	var f := from_dir.normalized()
	var t := to_dir.normalized()
	var d := clampf(f.dot(t), -0.9999, 0.9999)
	if d > 0.99995:
		return Quaternion.IDENTITY
	var axis := f.cross(t)
	if axis.length_squared() < 1e-8:
		return Quaternion.IDENTITY
	var ang := minf(acos(d), max_rad)
	return Quaternion(axis.normalized(), ang)


func _update_cloth_physics(delta: float) -> void:
	if not _skel or _cloth_chains.is_empty():
		return
	var dt := minf(delta, 0.025)
	var skel_xf := _skel.global_transform
	var skel_b_inv := skel_xf.basis.inverse()

	var hip_w := _bone_world_pos("Hips")
	var spine_w := _bone_world_pos("Spine")
	var chest_w := _bone_world_pos("Chest")
	var neck_w := _bone_world_pos("Neck2")
	var l_hip := _bone_world_pos("Left leg")
	var l_knee := _bone_world_pos("Left knee")
	var r_hip := _bone_world_pos("Right leg")
	var r_knee := _bone_world_pos("Right knee")
	var l_arm := _bone_world_pos("Left arm")
	var l_elb := _bone_world_pos("Left elbow")
	var r_arm := _bone_world_pos("Right arm")
	var r_elb := _bone_world_pos("Right elbow")

	for chain in _cloth_chains:
		var idxs: Array[int] = chain["bones"]
		var ap_idx: int = chain["anchor_parent"]
		var grp: String = chain["grp"]
		var is_tail: bool = grp == "hair" and _skel.get_bone_name(idxs[0]).begins_with("Tail")
		var stiff: float = chain["stiff"]
		var damp: float = chain["damp"]
		var grav: float = chain["grav"]
		var phase: float = chain["phase"]
		var pos_w: Array[Vector3] = chain["pos"]
		var vel_w: Array[Vector3] = chain["vel"]
		var seg_lens: Array[float] = chain["seg_lens"]
		var rest_offs: Array[Vector3] = chain["rest_offs"]
		var min_radii: Array[float] = chain["min_radii"]
		var rest_dirs_p: Array[Vector3] = chain["rest_dirs_p"]

		pos_w[0] = skel_xf * _skel.get_bone_global_pose(idxs[0]).origin
		var pw_basis := skel_xf.basis * _skel.get_bone_global_pose(ap_idx).basis
		var decay := exp(-damp * dt)

		for k in range(1, idxs.size()):
			var rest_target := pos_w[0] + pw_basis * rest_offs[k]
			if is_tail:
				# ponytails hang straight down from the root with a little drift, instead of holding the flared rest pose
				var hang_len := 0.0
				for j in range(k):
					hang_len += seg_lens[j]
				rest_target = rest_target.lerp(pos_w[0] + Vector3(0.0, -hang_len, 0.0), 0.25)
			var flutter := Vector3(sin(_anim_t * 3.8 + phase), 0.0, cos(_anim_t * 3.4 + phase)) * (0.18 * _walk_blend)
			var force := (rest_target - pos_w[k]) * stiff + Vector3(0.0, grav, 0.0) + flutter
			vel_w[k] = (vel_w[k] + force * dt) * decay
			var p := pos_w[k] + vel_w[k] * dt
			var max_dev := 0.14 if is_tail else (0.16 if grp == "hair" else 0.07)
			var dev := p - rest_target
			if dev.length() > max_dev:
				p = rest_target + dev.normalized() * max_dev

			if grp == "skirt":
				p = _push_capsule(p, hip_w + Vector3(0.0, 0.06, 0.0), hip_w - Vector3(0.0, 0.11, 0.0), 0.132, hip_w)
				p = _push_capsule(p, l_hip, l_knee, 0.106, hip_w)
				p = _push_capsule(p, r_hip, r_knee, 0.106, hip_w)
				var hvec := Vector2(p.x - hip_w.x, p.z - hip_w.z)
				var min_r: float = min_radii[k]
				if hvec.length() < min_r and hvec.length() > 1e-4:
					var hdir := hvec.normalized() * min_r
					p.x = hip_w.x + hdir.x
					p.z = hip_w.z + hdir.y
			elif grp == "sweater":
				p = _push_capsule(p, hip_w, chest_w, 0.114, chest_w)
			elif grp == "hair":
				p = _push_capsule(p, spine_w, neck_w, 0.115, chest_w)
				if is_tail:
					p = _push_capsule(p, hip_w + Vector3(0.0, 0.1, 0.0), chest_w, 0.13, chest_w)
				p = _push_capsule(p, l_arm, l_elb, 0.062, chest_w)
				p = _push_capsule(p, r_arm, r_elb, 0.062, chest_w)

			var prev_p := pos_w[k - 1]
			var seg_v := p - prev_p
			var slen := seg_v.length()
			if slen > 1e-5:
				p = prev_p + (seg_v / slen) * seg_lens[k - 1]
			else:
				p = rest_target
			vel_w[k] = (p - pos_w[k]) / maxf(dt, 0.001)
			if vel_w[k].length() > 3.2:
				vel_w[k] = vel_w[k].normalized() * 3.2
			pos_w[k] = p

		for k in range(idxs.size() - 1):
			var bk := idxs[k]
			var pb := _skel.get_bone_parent(bk)
			var parent_g_b := _skel.get_bone_global_pose(pb).basis
			var dir_skel := skel_b_inv * (pos_w[k + 1] - pos_w[k])
			if dir_skel.length_squared() < 1e-8:
				continue
			var dir_in_parent := (parent_g_b.inverse() * dir_skel.normalized()).normalized()
			var dq := _clamped_arc(rest_dirs_p[k], dir_in_parent, 0.85)
			if grp == "skirt":
				dq = Quaternion.IDENTITY.slerp(dq, 0.45) # damp pleat shear so panels stay edge to edge
			var rest_q: Quaternion = _skel.get_bone_rest(bk).basis.get_rotation_quaternion()
			_skel.set_bone_pose_rotation(bk, dq * rest_q)

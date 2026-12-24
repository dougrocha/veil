package graphics

@(shader_shared)
MAX_POINT_LIGHTS :: 512
@(shader_shared)
MAX_DIRECTIONAL_LIGHTS :: 2
@(shader_shared)
MAX_SPOT_LIGHTS :: 32

@(shader_shared)
LightType :: enum u32 {
	Directional,
	Spot,
	Point,
}

LightTypes :: bit_set[LightType;u32]

LIGHT_TYPES_ALL :: LightTypes{.Directional, .Spot, .Point}

@(shader_shared)
GpuAmbientLight :: struct #max_field_align(16) {
	color_brightness: Vec4,
	sky_mip_count:    u32, // 0: no sky IBL, flat ambient
	sky_intensity:    f32,
	_pad1:            u32,
	_pad2:            u32,
}

@(shader_shared)
GpuPointLight :: struct #max_field_align(16) {
	position_range:  Vec4,
	color_intensity: Vec4,
}

@(shader_shared)
GpuDirectionalLight :: struct #max_field_align(16) {
	direction_intensity:  Vec4,
	color_shadow_maximum: Vec4,
}

@(shader_shared)
GpuSpotLight :: struct #max_field_align(16) {
	position_range:  Vec4,
	direction_inner: Vec4,
	color_outer:     Vec4,
	intensity_pad:   Vec4,
}

LightData :: struct {
	ambient_light:           AmbientLight,
	point_lights:            [MAX_POINT_LIGHTS]PointLight,
	directional_lights:      [MAX_DIRECTIONAL_LIGHTS]DirectionalLight,
	spot_lights:             [MAX_SPOT_LIGHTS]SpotLight,
	point_light_count:       u32,
	directional_light_count: u32,
	spot_light_count:        u32,
}

AmbientLight :: struct {
	color:         Vec4,
	brightness:    f32, // flat ambient, used when the sky doesn't light the scene
	sky_intensity: f32, // > 0 lights the scene from the skybox (IBL) instead
}

// Light intensities are unitless. Radiance is color * intensity; point and spot lights fall off
// with inverse-square distance, windowed to zero at range.
PointLight :: struct {
	pos:                Vec3,
	range, shadow_near: f32,
	color:              Vec3,
	intensity:          f32,
}

DirectionalLight :: struct {
	direction:                          Vec3,
	color:                              Vec3,
	intensity, shadow_maximum_distance: f32,
}

SpotLight :: struct {
	pos:                              Vec3,
	range, shadow_near, inner_cutoff: f32,
	direction:                        Vec3,
	outer_cutoff:                     f32,
	color:                            Vec3,
	intensity:                        f32,
}

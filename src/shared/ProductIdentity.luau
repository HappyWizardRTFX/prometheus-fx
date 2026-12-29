--!strict
-- Product-owned identities are explicit. Harness/repository identifiers do not
-- participate in the rename, and unknown scene attributes are never prefixes.
return table.freeze({
	name = "Prometheus FX",
	version = "1.2.1",
	short = "PFX",
	selectionHint = "Select a ParticleEmitter\nto edit its curves",
	idPrefix = "PrometheusFX.",
	displayPrefix = "PFX: ",
	preferences = table.freeze({
		key = "PrometheusFXPreferencesV2",
		legacy = table.freeze({ "RobloxRTFXPreferencesV2", "RTFX.Preferences.v2", "RTFX.Preferences.v1" }),
	}),
	gradients = table.freeze({ key = "PrometheusFXColorPresetsV1", legacy = "RobloxRTFXColorPresetsV1" }),
	presets = table.freeze({ key = "PrometheusFXEffectPresetsV1" }),
	authoring = table.freeze({
		name = "PFX_Authoring",
		legacyName = "RTFX_Authoring",
		brightnessPayload = "PFX_BrightnessPayload_v1",
		attributes = table.freeze({
			PFX_Size_v1 = "RTFX_Size_v1",
			PFX_Transparency_v1 = "RTFX_Transparency_v1",
			PFX_Squash_v1 = "RTFX_Squash_v1",
			PFX_Color_v1 = "RTFX_Color_v1",
		}),
	}),
	runtime = table.freeze({
		name = "PFX",
		package = "PrometheusFX",
		version = 33,
		bootstrap = "PFXAutoPlay",
		owner = "PFXRuntimePackage",
		versionKey = "PFXRuntimeVersion",
		manifest = "PFXRuntimeSourceHash",
		legacyName = "RTFX",
		legacyPackage = "RobloxRTFX",
		legacyBootstrap = "RTFXAutoPlay",
		legacyOwner = "RTFXRuntimePackage",
		legacyVersion = "RTFXRuntimeVersion",
		legacyManifest = "RTFXRuntimeSourceHash",
	}),
	temporary = table.freeze({
		attribute = "PFXTemporaryPreview",
		legacy = "RTFXTemporaryPreview",
		formatKey = "PFXTexturePreviewFormat",
		format = "PrometheusFX.TexturePreview.v1",
		session = "PFXTexturePreviewSession",
	}),
	isolation = table.freeze({
		attribute = "PFX_Muted",
		legacy = "RTFX_Muted",
		suffix = " [muted · PFX]",
		previousSuffix = " [PFX muted]",
		legacySuffix = " [RTFX muted]",
	}),
})

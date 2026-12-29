--!strict
-- The Game Script this plugin can install.
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local Bundle = {}

-- Creates the functions that prepare the bundle.
function Bundle.create(installer: Context.Context)
	local options = installer.options
	local readSource = installer.readSource
	local controller = installer.controller
	local watched = installer.watched

	local function changed()
		if controller.closed then
			return
		end

		controller.dirty = true

		if options.changed then
			options.changed()
		end
	end
	installer.changed = changed

	local function wire(nodes: Context.Nodes)
		for _, node in nodes do
			table.insert(watched, node.instance.Changed:Connect(changed))
			table.insert(watched, node.instance.AttributeChanged:Connect(changed))
			table.insert(watched, node.instance.ChildAdded:Connect(changed))
			table.insert(watched, node.instance.ChildRemoved:Connect(changed))
		end
	end
	installer.wire = wire

	local function prepareBundle()
		if not installer.bundleReady then
			local bundledBoot =
				assert(options.bundle:FindFirstChild("AutoPlay"), "Bundled bootstrap is missing.")

			installer.expected, installer.expectedBoot =
				Helpers.readNodes(options.bundle, readSource),
				Helpers.readNodes(bundledBoot, readSource, true)

			installer.expectedCompat = {
				[""] = {
					instance = options.bundle,
					source = Helpers.forwardSource,
					unsaved = false,
					signature = "ModuleScript\0"
						.. Helpers.forwardSource
						.. "\0PFXRuntimeCompatibility=boolean:true",
				},
			}

			installer.expectedFingerprint, installer.expectedBootFingerprint =
				Helpers.fingerprint(installer.expected), Helpers.fingerprint(installer.expectedBoot)
			installer.expectedCompatFingerprint = Helpers.fingerprint(installer.expectedCompat)
			installer.expectedHash, installer.expectedBootHash, installer.expectedCompatHash =
				Helpers.digest(installer.expectedFingerprint),
				Helpers.digest(installer.expectedBootFingerprint),
				Helpers.digest(installer.expectedCompatFingerprint)

			installer.bundleReady = true
		end
	end
	installer.prepareBundle = prepareBundle
end

return Bundle

--!strict
-- What several modules of this folder use.
local Identity = require(script.Parent.Parent.Parent.Shared.ProductIdentity)
local Contract = require(script.Parent.Contract)

local Helpers = {}

Helpers.key = Identity.preferences.key

Helpers.startupMessage =
	"Settings were unavailable at startup. Reload Prometheus FX before saving settings; saved choices are preserved."

function Helpers.clearPending(self: Contract.Store, confirmed: boolean?)
	self.pending, self.appearanceModel, self.appearanceIntent = nil, nil, nil
	if self.window then
		self.window.scope = nil
		self.window.pendingBaseline = nil
		for _, receipt in self.window.receipts do
			receipt.confirmed = confirmed == true
		end

		table.clear(self.window.receipts)
	end
end

return Helpers

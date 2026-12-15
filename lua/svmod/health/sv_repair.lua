-- @class SV_Vehicle
-- @serverside

util.AddNetworkString("SV_StartRepair")
net.Receive("SV_StartRepair", function(_, ply)
	local veh = net.ReadEntity()
	if not SVMOD:IsVehicle(veh) then return end

	local weapon = ply:GetActiveWeapon()
	if not IsValid(weapon) then return end
	if weapon:GetClass() ~= "sv_wrench" then return end

	local index = net.ReadUInt(4)

	veh:SV_StartRepair(ply, index)
end)

util.AddNetworkString("SV_StopRepair")
net.Receive("SV_StopRepair", function(_, ply)
	local Vehicle = net.ReadEntity()
	if not SVMOD:IsVehicle(Vehicle) then return end

	Vehicle:SV_StopRepair(ply)
end)

local function getTimerName(veh, ply)
	return "SV_RepairVehicle_" .. veh:EntIndex() .. "_" .. ply:UserID()
end

-- Starts the repair of the vehicle by a player.
-- @tparam Player ply Player who starts the repair
-- @internal
function SVMOD.Metatable:SV_StartRepair(ply, partIndex)
	if not IsValid(ply) or not ply:Alive() or ply:InVehicle() then return end
	if not self.SV_Data or not self.SV_Data.Parts then return end
	if ply:GetPos():DistToSqr(self:GetPos()) > 50000 then return end

	local partCount = #self.SV_Data.Parts
	if partIndex < 1 or partCount < partIndex then return end

	local part = self.SV_Data.Parts[partIndex]
	if not part or not part.GetHealth or not part.SetHealth then return end

	local maxHealth = part.Type == "engine" and self:SV_GetMaxHealth() or 100
	if maxHealth <= 0 then return end

	if part:GetHealth() >= maxHealth then
		self:SV_SyncHealth(ply)
		return
	end

	local veh = self
	local timerName = getTimerName(self, ply)
	if SVMOD:IsVehicle(ply.SV_RepairVehicle) then
		ply.SV_RepairVehicle:SV_StopRepair(ply)
	end
	ply.SV_RepairVehicle = self

	net.Start("SV_StartRepair")
	net.WriteEntity(self)
	net.WriteEntity(ply)
	net.SendPVS(ply:GetPos())

	hook.Run("SV_PlayerStartedRepair", self, ply)

	timer.Create(timerName, 1, 0, function()
		if not IsValid(ply) then
			timer.Remove(timerName)
			return
		end

		if not SVMOD:IsVehicle(veh) then
			if ply.SV_RepairVehicle == veh then
				ply.SV_RepairVehicle = nil
			end

			net.Start("SV_StopRepair")
			net.WriteEntity(ply)
			net.SendPVS(ply:GetPos())

			timer.Remove(timerName)
			return
		end

		local weapon = ply:GetActiveWeapon()
		if
			not ply:Alive()
			or ply:InVehicle()
			or not IsValid(weapon)
			or weapon:GetClass() ~= "sv_wrench"
			or ply:GetPos():DistToSqr(self:GetPos()) > 50000
		then
			self:SV_StopRepair(ply)
			return
		end

		local oldHealth = part:GetHealth()
		if oldHealth >= maxHealth then
			self:SV_SyncHealth(ply)
			self:SV_StopRepair(ply)
			return
		end

		local newHealth = math.min(maxHealth, math.floor(oldHealth + (2.5 * partCount)))
		local repairAmount = newHealth - oldHealth
		if repairAmount <= 0 then
			self:SV_StopRepair(ply)
			return
		end

		if hook.Run("SV_CanRepairPart", self, partIndex, ply, repairAmount) == false then
			self:SV_StopRepair(ply)
			return
		end

		part:SetHealth(newHealth)

		local currentHealth = part:GetHealth()
		if currentHealth <= oldHealth then
			self:SV_StopRepair(ply)
			return
		end

		if part.WheelID ~= nil then
			self:SV_StopPunctureWheel(part.WheelID)
		end

		local phys = self:GetPhysicsObject()
		if IsValid(phys) then
			phys:ApplyForceCenter(Vector(20000, 20000, 20000))
		end

		hook.Run("SV_PartHealthChanged", self, partIndex, oldHealth, currentHealth, ply)

		if currentHealth >= maxHealth then
			hook.Run("SV_PartRepaired", self, ply)
			self:SV_StopRepair(ply)
		end
	end)
end

-- Stops the repair of the vehicle by a player.
-- @tparam Player ply Player who stops the repair
-- @internal
function SVMOD.Metatable:SV_StopRepair(ply)
	if not IsValid(ply) then return end

	local timerName = getTimerName(self, ply)
	if not timer.Exists(timerName) then return end

	timer.Remove(timerName)
	if ply.SV_RepairVehicle == self then
		ply.SV_RepairVehicle = nil
	end

	net.Start("SV_StopRepair")
	net.WriteEntity(ply)
	net.SendPVS(ply:GetPos())

	hook.Run("SV_PlayerStoppedRepair", self, ply)
end
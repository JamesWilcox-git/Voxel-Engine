--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Hash = require(Shared:WaitForChild("Hash"))

local CaveGenerator = {}
CaveGenerator.__index = CaveGenerator

local function saturate(value: number): number
	return math.clamp(value, 0, 1)
end

function CaveGenerator.new(worldSeed: number)
	local self = setmetatable({}, CaveGenerator)
	self.CarveRequestCount = 0
	self.ProfileStrengthEvaluationCount = 0
	self.WarpOffsetX = Hash.RandomSeed(worldSeed, 8191) % 4096
	self.WarpOffsetZ = Hash.RandomSeed(worldSeed, 131071) % 4096
	self.OffsetA = Vector3.new(
		Hash.RandomSeed(worldSeed, 5101) % 4096,
		Hash.RandomSeed(worldSeed, 5107) % 4096,
		Hash.RandomSeed(worldSeed, 5113) % 4096
	)
	self.OffsetB = Vector3.new(
		Hash.RandomSeed(worldSeed, 6113) % 4096,
		Hash.RandomSeed(worldSeed, 6121) % 4096,
		Hash.RandomSeed(worldSeed, 6131) % 4096
	)
	self.OffsetC = Vector3.new(
		Hash.RandomSeed(worldSeed, 7151) % 4096,
		Hash.RandomSeed(worldSeed, 7159) % 4096,
		Hash.RandomSeed(worldSeed, 7177) % 4096
	)
	return self
end

function CaveGenerator:GetColumnWarpOffset(x: number, z: number): number
	local broadWarp = math.noise(
		(x + self.WarpOffsetX) / 26,
		(z + self.WarpOffsetZ) / 26
	)
	local detailWarp = math.noise(
		(x + self.WarpOffsetX) / 11,
		(z + self.WarpOffsetZ) / 11
	)
	return (broadWarp * 0.75 + detailWarp * 0.25)
		* Config.Caves.VerticalWarpBlocks
end

function CaveGenerator:_noise(
	x: number,
	y: number,
	z: number,
	scale: Vector3,
	offset: Vector3
): number
	return math.noise(
		(x + offset.X) / scale.X,
		(y + offset.Y) / scale.Y,
		(z + offset.Z) / scale.Z
	)
end

function CaveGenerator:IsCarved(
	x: number,
	y: number,
	z: number,
	exteriorDensity: number,
	knownColumnWarpOffset: number?
): boolean
	self.CarveRequestCount += 1
	local settings = Config.Caves
	if not settings.Enabled
		or y < settings.BottomSolidBlocks
		or y >= Config.World.HeightBlocks - settings.TopSolidBlocks
		or exteriorDensity < settings.MinimumCover
	then
		return false
	end

	self.ProfileStrengthEvaluationCount += 1
	-- A voxel is carved when either the tunnel signal or the room signal
	-- reaches the threshold. The fields are evaluated one at a time and the
	-- function returns as soon as the answer is settled; most solid voxels
	-- need one or two of the three.
	local warpOffset = knownColumnWarpOffset
		or self:GetColumnWarpOffset(x, z)
	local warpedY = math.clamp(
		y + warpOffset,
		0,
		Config.World.HeightBlocks - 1
	)
	local progress = saturate(
		(warpedY + 0.5) / Config.World.HeightBlocks
	)
	local depthBonus = (0.58 - progress) * 0.025
	local feather = settings.SignalFeather
	local threshold = settings.StrengthThreshold
	-- Signal below which the strength cannot reach the threshold, with a
	-- small margin so rounding never changes an answer.
	local floorSignal = (threshold - 0.5) * feather - 1e-6
	local offsetA = self.OffsetA
	local primaryScale = settings.PrimaryScale
	local first = math.noise(
		(x + offsetA.X) / primaryScale.X,
		(y + offsetA.Y) / primaryScale.Y,
		(z + offsetA.Z) / primaryScale.Z
	)
	-- The tunnel signal is at most Width - |first|; the second field can
	-- only lower it.
	if settings.Width - math.abs(first) + depthBonus >= floorSignal then
		local offsetB = self.OffsetB
		local secondaryScale = settings.SecondaryScale
		local second = math.noise(
			(x + z * 0.31 + offsetB.X) / secondaryScale.X,
			(y - x * 0.17 + offsetB.Y) / secondaryScale.Y,
			(z - x * 0.23 + offsetB.Z) / secondaryScale.Z
		)
		local tunnel = settings.Width
			- math.max(math.abs(first), math.abs(second))
		if saturate(0.5 + (tunnel + depthBonus) / feather) >= threshold then
			return true
		end
	end
	if exteriorDensity < settings.RoomMinimumCover then
		return false
	end
	local offsetC = self.OffsetC
	local roomScale = settings.RoomScale
	local room = math.noise(
		(x + offsetC.X) / roomScale.X,
		(y + offsetC.Y) / roomScale.Y,
		(z + offsetC.Z) / roomScale.Z
	) - settings.RoomThreshold
	return saturate(0.5 + room / feather) >= threshold
end

function CaveGenerator:GetPerformanceStats()
	return {
		CaveCarveRequestCount = self.CarveRequestCount,
		CaveProfileStrengthEvaluationCount =
			self.ProfileStrengthEvaluationCount,
	}
end

return CaveGenerator

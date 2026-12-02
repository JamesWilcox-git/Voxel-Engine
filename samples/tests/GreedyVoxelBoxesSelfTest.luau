--!strict

local GreedyVoxelBoxes = require(script.Parent:WaitForChild("GreedyVoxelBoxes"))

local SelfTest = {}

local function volume(box): number
	return box.Size.X * box.Size.Y * box.Size.Z
end

function SelfTest.Run()
	local full = GreedyVoxelBoxes.DecomposeGrid(
		4,
		3,
		2,
		function(): boolean
			return true
		end
	)
	assert(#full == 1, "a filled region should merge into one box")
	assert(full[1].Minimum == Vector3.zero)
	assert(full[1].Size == Vector3.new(4, 3, 2))

	local occupied = {
		["0,0,0"] = true,
		["1,0,0"] = true,
		["0,1,0"] = true,
		["1,1,0"] = true,
		["3,0,1"] = true,
	}
	local split = GreedyVoxelBoxes.DecomposeGrid(
		4,
		2,
		2,
		function(x: number, y: number, z: number): boolean
			return occupied[string.format("%d,%d,%d", x, y, z)] == true
		end
	)
	local covered = 0
	for _, box in split do
		covered += volume(box)
	end
	assert(#split == 2, "separate islands should remain separate")
	assert(covered == 5, "decomposition must preserve occupied volume")

	local shifted = GreedyVoxelBoxes.DecomposeRegion(
		Vector3.new(-8, 4, -16),
		Vector3.new(2, 2, 2),
		function(x: number, y: number, z: number): boolean
			return x == -8 and y == 4 and z == -16
		end
	)
	assert(#shifted == 1)
	assert(shifted[1].Minimum == Vector3.new(-8, 4, -16))
	assert(shifted[1].Size == Vector3.one)
	return true
end

return table.freeze(SelfTest)

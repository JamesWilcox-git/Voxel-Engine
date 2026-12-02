--!strict

--[[
	Deterministically decomposes occupied voxel cells into non-overlapping
	axis-aligned integer boxes. The result is exact: every solid cell is
	covered once and no air cell is included.
]]

local GreedyVoxelBoxes = {}

export type GridBox = {
	Minimum: Vector3,
	Size: Vector3,
}

export type GridSampler = (x: number, y: number, z: number) -> boolean

local function assertPositiveInteger(value: number, label: string)
	assert(
		value == value and value % 1 == 0 and value > 0,
		label .. " must be a positive integer"
	)
end

local function indexOf(
	x: number,
	y: number,
	z: number,
	sizeX: number,
	sizeZ: number
): number
	return x + z * sizeX + y * sizeX * sizeZ
end

function GreedyVoxelBoxes.DecomposeGrid(
	sizeX: number,
	sizeY: number,
	sizeZ: number,
	isSolid: GridSampler
): { GridBox }
	assertPositiveInteger(sizeX, "sizeX")
	assertPositiveInteger(sizeY, "sizeY")
	assertPositiveInteger(sizeZ, "sizeZ")

	local cellCount = sizeX * sizeY * sizeZ
	local occupied = buffer.create(cellCount)
	local claimed = buffer.create(cellCount)

	for y = 0, sizeY - 1 do
		for z = 0, sizeZ - 1 do
			for x = 0, sizeX - 1 do
				if isSolid(x, y, z) then
					buffer.writeu8(
						occupied,
						indexOf(x, y, z, sizeX, sizeZ),
						1
					)
				end
			end
		end
	end

	local function isAvailable(x: number, y: number, z: number): boolean
		local index = indexOf(x, y, z, sizeX, sizeZ)
		return buffer.readu8(occupied, index) ~= 0
			and buffer.readu8(claimed, index) == 0
	end

	local boxes: { GridBox } = {}
	for y = 0, sizeY - 1 do
		for z = 0, sizeZ - 1 do
			for x = 0, sizeX - 1 do
				if not isAvailable(x, y, z) then
					continue
				end

				local width = 1
				while x + width < sizeX
					and isAvailable(x + width, y, z)
				do
					width += 1
				end

				local depth = 1
				while z + depth < sizeZ do
					local available = true
					for testX = x, x + width - 1 do
						if not isAvailable(testX, y, z + depth) then
							available = false
							break
						end
					end
					if not available then
						break
					end
					depth += 1
				end

				local height = 1
				while y + height < sizeY do
					local available = true
					for testZ = z, z + depth - 1 do
						for testX = x, x + width - 1 do
							if not isAvailable(
								testX,
								y + height,
								testZ
							) then
								available = false
								break
							end
						end
						if not available then
							break
						end
					end
					if not available then
						break
					end
					height += 1
				end

				for claimY = y, y + height - 1 do
					for claimZ = z, z + depth - 1 do
						for claimX = x, x + width - 1 do
							buffer.writeu8(
								claimed,
								indexOf(
									claimX,
									claimY,
									claimZ,
									sizeX,
									sizeZ
								),
								1
							)
						end
					end
				end

				table.insert(boxes, {
					Minimum = Vector3.new(x, y, z),
					Size = Vector3.new(width, height, depth),
				})
			end
		end
	end
	return boxes
end

function GreedyVoxelBoxes.DecomposeRegion(
	minimum: Vector3,
	size: Vector3,
	isSolid: GridSampler
): { GridBox }
	assert(
		minimum.X % 1 == 0
			and minimum.Y % 1 == 0
			and minimum.Z % 1 == 0,
		"minimum must contain integer block coordinates"
	)
	local localBoxes = GreedyVoxelBoxes.DecomposeGrid(
		size.X,
		size.Y,
		size.Z,
		function(x: number, y: number, z: number): boolean
			return isSolid(
				minimum.X + x,
				minimum.Y + y,
				minimum.Z + z
			)
		end
	)
	for _, box in localBoxes do
		box.Minimum += minimum
	end
	return localBoxes
end

return table.freeze(GreedyVoxelBoxes)

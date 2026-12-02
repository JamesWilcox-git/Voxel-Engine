--!strict

local ChunkCoordinates = require(script.Parent:WaitForChild("ChunkCoordinates"))
local MaterialPalette = require(script.Parent:WaitForChild("MaterialPalette"))
local BlockStateCodec = require(script.Parent:WaitForChild("BlockStateCodec"))
local DimensionCatalog = require(
	script.Parent.Parent:WaitForChild("DimensionCatalog")
)

local ChunkWireCodec = {}

local REMOVAL_BYTES = ChunkCoordinates.CELL_COUNT / 8
local PLACED_ENTRY_BYTES = 3
local DENSE4_PLACED_BYTES = ChunkCoordinates.CELL_COUNT / 2
local DENSE8_PLACED_BYTES = ChunkCoordinates.CELL_COUNT
local DENSE4_PLACED_ENCODING = "Dense4"
local DENSE8_PLACED_ENCODING = "Dense8"
local OPERATION_ENTRY_BYTES = 4
local STATE_ENTRY_BYTES = 4
local OPERATION_STATE_BYTES = 2

local OPERATION_TO_CODE = table.freeze({
	RemoveNatural = 0,
	Place = 1,
	RemovePlaced = 2,
	ReplaceNatural = 3,
	RestoreNatural = 4,
	UpdatePlaced = 5,
})

local CODE_TO_OPERATION = table.freeze({
	[0] = "RemoveNatural",
	[1] = "Place",
	[2] = "RemovePlaced",
	[3] = "ReplaceNatural",
	[4] = "RestoreNatural",
	[5] = "UpdatePlaced",
})

local function isInteger(value: any): boolean
	return type(value) == "number"
		and value == value
		and value ~= math.huge
		and value ~= -math.huge
		and value % 1 == 0
end

local function isRevision(value: any): boolean
	return isInteger(value) and value >= 0
end

local function validCoordinates(value: any): boolean
	return type(value) == "table"
		and isInteger(value.ChunkX)
		and isInteger(value.ChunkY)
		and isInteger(value.ChunkZ)
end

local function dimensionId(value: any): DimensionCatalog.DimensionId
	local candidate = if type(value) == "table"
		then value.DimensionId
		else nil
	return DimensionCatalog.Require(
		candidate or DimensionCatalog.DEFAULT_ID
	)
end

local function validIndex(index: any): boolean
	return isInteger(index) and ChunkCoordinates.IsValidIndex(index)
end

local function validMaterial(materialId: any): boolean
	return isInteger(materialId) and MaterialPalette.IsSolid(materialId)
end

local function cloneBuffer(source: buffer): buffer
	local result = buffer.create(buffer.len(source))
	buffer.copy(result, 0, source, 0, buffer.len(source))
	return result
end

local function encodeDensePlaced(cells: { any }, encoding: string): buffer
	local result = buffer.create(
		if encoding == DENSE8_PLACED_ENCODING
			then DENSE8_PLACED_BYTES
			else DENSE4_PLACED_BYTES
	)
	for _, cell in cells do
		if encoding == DENSE8_PLACED_ENCODING then
			buffer.writeu8(result, cell.Index, cell.MaterialId)
			continue
		end
		local byteOffset = math.floor(cell.Index / 2)
		local current = buffer.readu8(result, byteOffset)
		local materialId = cell.MaterialId
		if cell.Index % 2 == 0 then
			buffer.writeu8(
				result,
				byteOffset,
				bit32.bor(bit32.band(current, 0xF0), materialId)
			)
		else
			buffer.writeu8(
				result,
				byteOffset,
				bit32.bor(
					bit32.band(current, 0x0F),
					bit32.lshift(materialId, 4)
				)
			)
		end
	end
	return result
end

function ChunkWireCodec.EncodeSnapshot(snapshot: any): any
	assert(validCoordinates(snapshot), "snapshot has invalid chunk coordinates")
	assert(isRevision(snapshot.Revision), "snapshot has invalid revision")
	assert(
		typeof(snapshot.RemovedMask) == "buffer"
			and buffer.len(snapshot.RemovedMask) == REMOVAL_BYTES,
		"snapshot removal mask has invalid length"
	)
	assert(type(snapshot.PlacedCells) == "table", "snapshot placed cells missing")
	assert(
		#snapshot.PlacedCells <= ChunkCoordinates.CELL_COUNT,
		"snapshot has too many placed cells"
	)

	local denseEncoding = DENSE4_PLACED_ENCODING
	local stateCount = 0
	local previousIndex = -1
	for _, cell in snapshot.PlacedCells do
		assert(type(cell) == "table", "invalid placed cell")
		assert(validIndex(cell.Index), "invalid placed cell index")
		assert(validMaterial(cell.MaterialId), "invalid placed material")
		assert(
			cell.Index > previousIndex,
			"placed cells must be sorted and unique"
		)
		if cell.MaterialId > 15 then
			denseEncoding = DENSE8_PLACED_ENCODING
		end
		local stateWord = cell.StateWord or BlockStateCodec.NONE
		assert(BlockStateCodec.IsValid(stateWord), "invalid placed block state")
		if stateWord ~= BlockStateCodec.NONE then
			stateCount += 1
		end
		previousIndex = cell.Index
	end
	local stateData: buffer? = nil
	if stateCount > 0 then
		stateData = buffer.create(stateCount * STATE_ENTRY_BYTES)
		local stateIndex = 0
		for _, cell in snapshot.PlacedCells do
			local stateWord = cell.StateWord or BlockStateCodec.NONE
			if stateWord ~= BlockStateCodec.NONE then
				local offset = stateIndex * STATE_ENTRY_BYTES
				buffer.writeu16(stateData, offset, cell.Index)
				buffer.writeu16(stateData, offset + 2, stateWord)
				stateIndex += 1
			end
		end
	end
	local denseBytes = if denseEncoding == DENSE8_PLACED_ENCODING
		then DENSE8_PLACED_BYTES
		else DENSE4_PLACED_BYTES
	local useDensePlaced = #snapshot.PlacedCells * PLACED_ENTRY_BYTES
		> denseBytes
	local placedData = if useDensePlaced
		then encodeDensePlaced(snapshot.PlacedCells, denseEncoding)
		else buffer.create(#snapshot.PlacedCells * PLACED_ENTRY_BYTES)
	if not useDensePlaced then
		for entryIndex, cell in snapshot.PlacedCells do
			local offset = (entryIndex - 1) * PLACED_ENTRY_BYTES
			buffer.writeu16(placedData, offset, cell.Index)
			buffer.writeu8(placedData, offset + 2, cell.MaterialId)
		end
	end

	return {
		DimensionId = dimensionId(snapshot),
		ChunkX = snapshot.ChunkX,
		ChunkY = snapshot.ChunkY,
		ChunkZ = snapshot.ChunkZ,
		Revision = snapshot.Revision,
		RemovedMask = cloneBuffer(snapshot.RemovedMask),
		PlacedData = placedData,
		PlacedEncoding = if useDensePlaced
			then denseEncoding
			else nil,
		StateData = stateData,
	}
end

function ChunkWireCodec.DecodeSnapshot(wire: any): (any?, string?)
	local placedEncoding = if type(wire) == "table"
		then wire.PlacedEncoding
		else nil
	if not validCoordinates(wire)
		or not DimensionCatalog.IsValid(wire.DimensionId)
		or not isRevision(wire.Revision)
		or typeof(wire.RemovedMask) ~= "buffer"
		or buffer.len(wire.RemovedMask) ~= REMOVAL_BYTES
		or typeof(wire.PlacedData) ~= "buffer"
		or (
			placedEncoding ~= nil
			and placedEncoding ~= DENSE4_PLACED_ENCODING
			and placedEncoding ~= DENSE8_PLACED_ENCODING
		)
	then
		return nil, "InvalidSnapshot"
	end

	local placedCells = {}
	local cellsByIndex: { [number]: any } = {}
	if placedEncoding == DENSE4_PLACED_ENCODING
		or placedEncoding == DENSE8_PLACED_ENCODING
	then
		local expectedBytes = if placedEncoding == DENSE8_PLACED_ENCODING
			then DENSE8_PLACED_BYTES
			else DENSE4_PLACED_BYTES
		if buffer.len(wire.PlacedData) ~= expectedBytes then
			return nil, "InvalidPlacedData"
		end
		for index = 0, ChunkCoordinates.CELL_COUNT - 1 do
			local materialId
			if placedEncoding == DENSE8_PLACED_ENCODING then
				materialId = buffer.readu8(wire.PlacedData, index)
			else
				local packed = buffer.readu8(
					wire.PlacedData,
					math.floor(index / 2)
				)
				materialId = if index % 2 == 0
					then bit32.band(packed, 0x0F)
					else bit32.rshift(packed, 4)
			end
			if materialId == 0 then
				continue
			end
			if not validMaterial(materialId) then
				return nil, "InvalidPlacedData"
			end
			local cell = {
				Index = index,
				MaterialId = materialId,
				StateWord = BlockStateCodec.NONE,
			}
			table.insert(placedCells, cell)
			cellsByIndex[index] = cell
		end
	else
		if buffer.len(wire.PlacedData) % PLACED_ENTRY_BYTES ~= 0
			or buffer.len(wire.PlacedData)
				> ChunkCoordinates.CELL_COUNT * PLACED_ENTRY_BYTES
		then
			return nil, "InvalidPlacedData"
		end
		local previousIndex = -1
		local placedCount =
			buffer.len(wire.PlacedData) / PLACED_ENTRY_BYTES
		for entryIndex = 0, placedCount - 1 do
			local offset = entryIndex * PLACED_ENTRY_BYTES
			local index = buffer.readu16(wire.PlacedData, offset)
			local materialId =
				buffer.readu8(wire.PlacedData, offset + 2)
			if not validIndex(index)
				or not validMaterial(materialId)
				or index <= previousIndex
			then
				return nil, "InvalidPlacedData"
			end
			previousIndex = index
			local cell = {
				Index = index,
				MaterialId = materialId,
				StateWord = BlockStateCodec.NONE,
			}
			table.insert(placedCells, cell)
			cellsByIndex[index] = cell
		end
	end

	if wire.StateData ~= nil then
		if typeof(wire.StateData) ~= "buffer"
			or buffer.len(wire.StateData) % STATE_ENTRY_BYTES ~= 0
			or buffer.len(wire.StateData)
				> ChunkCoordinates.CELL_COUNT * STATE_ENTRY_BYTES
		then
			return nil, "InvalidStateData"
		end
		local previousStateIndex = -1
		local count = buffer.len(wire.StateData) / STATE_ENTRY_BYTES
		for entryIndex = 0, count - 1 do
			local offset = entryIndex * STATE_ENTRY_BYTES
			local index = buffer.readu16(wire.StateData, offset)
			local stateWord = buffer.readu16(wire.StateData, offset + 2)
			local cell = cellsByIndex[index]
			if cell == nil
				or index <= previousStateIndex
				or stateWord == BlockStateCodec.NONE
				or not BlockStateCodec.IsValid(stateWord)
			then
				return nil, "InvalidStateData"
			end
			previousStateIndex = index
			cell.StateWord = stateWord
		end
	end

	return {
		DimensionId = wire.DimensionId,
		ChunkX = wire.ChunkX,
		ChunkY = wire.ChunkY,
		ChunkZ = wire.ChunkZ,
		Revision = wire.Revision,
		RemovedMask = cloneBuffer(wire.RemovedMask),
		PlacedCells = placedCells,
	}, nil
end

function ChunkWireCodec.EncodeDelta(delta: any): any
	assert(validCoordinates(delta), "delta has invalid chunk coordinates")
	assert(isRevision(delta.BaseRevision), "delta has invalid base revision")
	assert(isRevision(delta.NewRevision), "delta has invalid new revision")
	assert(type(delta.Operations) == "table", "delta operations missing")
	assert(
		delta.NewRevision - delta.BaseRevision == #delta.Operations,
		"delta revisions must be contiguous"
	)

	local operationData = buffer.create(
		#delta.Operations * OPERATION_ENTRY_BYTES
	)
	local hasOperationState = false
	for _, operation in delta.Operations do
		local stateWord = operation.StateWord or BlockStateCodec.NONE
		assert(BlockStateCodec.IsValid(stateWord), "invalid operation state")
		hasOperationState = hasOperationState or stateWord ~= BlockStateCodec.NONE
	end
	local operationStateData = if hasOperationState
		then buffer.create(#delta.Operations * OPERATION_STATE_BYTES)
		else nil
	for operationIndex, operation in delta.Operations do
		assert(type(operation) == "table", "invalid delta operation")
		local operationCode = OPERATION_TO_CODE[operation.Kind]
		assert(operationCode ~= nil, "unknown delta operation kind")
		assert(validIndex(operation.Index), "invalid operation index")
		local materialId = operation.MaterialId
		if operation.Kind == "Place"
			or operation.Kind == "ReplaceNatural"
			or operation.Kind == "UpdatePlaced"
		then
			assert(validMaterial(materialId), "invalid placed material")
		else
			assert(
				isInteger(materialId)
					and materialId >= 0
					and materialId <= 255,
				"invalid operation material"
			)
		end
		local expectedRevision = delta.BaseRevision + operationIndex
		assert(
			operation.Revision == expectedRevision,
			"delta operation revisions must be contiguous"
		)
		local offset = (operationIndex - 1) * OPERATION_ENTRY_BYTES
		buffer.writeu8(operationData, offset, operationCode)
		buffer.writeu16(operationData, offset + 1, operation.Index)
		buffer.writeu8(operationData, offset + 3, materialId)
		if operationStateData then
			buffer.writeu16(
				operationStateData,
				(operationIndex - 1) * OPERATION_STATE_BYTES,
				operation.StateWord or BlockStateCodec.NONE
			)
		end
	end

	return {
		DimensionId = dimensionId(delta),
		ChunkX = delta.ChunkX,
		ChunkY = delta.ChunkY,
		ChunkZ = delta.ChunkZ,
		BaseRevision = delta.BaseRevision,
		NewRevision = delta.NewRevision,
		OperationData = operationData,
		OperationStateData = operationStateData,
	}
end

function ChunkWireCodec.DecodeDelta(wire: any): (any?, string?)
	if not validCoordinates(wire)
		or not DimensionCatalog.IsValid(wire.DimensionId)
		or not isRevision(wire.BaseRevision)
		or not isRevision(wire.NewRevision)
		or wire.NewRevision < wire.BaseRevision
		or typeof(wire.OperationData) ~= "buffer"
		or buffer.len(wire.OperationData) % OPERATION_ENTRY_BYTES ~= 0
	then
		return nil, "InvalidDelta"
	end

	local operationCount =
		buffer.len(wire.OperationData) / OPERATION_ENTRY_BYTES
	if operationCount > 512
		or wire.NewRevision - wire.BaseRevision ~= operationCount
	then
		return nil, "InvalidDeltaLength"
	end
	if wire.OperationStateData ~= nil
		and (typeof(wire.OperationStateData) ~= "buffer"
			or buffer.len(wire.OperationStateData)
				~= operationCount * OPERATION_STATE_BYTES)
	then
		return nil, "InvalidOperationStateData"
	end

	local operations = {}
	for operationIndex = 0, operationCount - 1 do
		local offset = operationIndex * OPERATION_ENTRY_BYTES
		local kind = CODE_TO_OPERATION[
			buffer.readu8(wire.OperationData, offset)
		]
		local index = buffer.readu16(wire.OperationData, offset + 1)
		local materialId = buffer.readu8(wire.OperationData, offset + 3)
		local stateWord = if wire.OperationStateData ~= nil
			then buffer.readu16(
				wire.OperationStateData,
				operationIndex * OPERATION_STATE_BYTES
			)
			else BlockStateCodec.NONE
		if kind == nil
			or not validIndex(index)
			or (
				(kind == "Place"
					or kind == "ReplaceNatural"
					or kind == "UpdatePlaced")
				and not validMaterial(materialId)
			)
			or not BlockStateCodec.IsValid(stateWord)
		then
			return nil, "InvalidOperationData"
		end
		table.insert(operations, {
			Revision = wire.BaseRevision + operationIndex + 1,
			OperationId = nil,
			Kind = kind,
			Index = index,
			MaterialId = materialId,
			StateWord = stateWord,
		})
	end

	return {
		DimensionId = wire.DimensionId,
		ChunkX = wire.ChunkX,
		ChunkY = wire.ChunkY,
		ChunkZ = wire.ChunkZ,
		BaseRevision = wire.BaseRevision,
		NewRevision = wire.NewRevision,
		Operations = operations,
	}, nil
end

function ChunkWireCodec.EstimateSnapshotBytes(wire: any): number
	if typeof(wire.RemovedMask) ~= "buffer"
		or typeof(wire.PlacedData) ~= "buffer"
	then
		return math.huge
	end
	return 64
		+ buffer.len(wire.RemovedMask)
		+ buffer.len(wire.PlacedData)
		+ (if typeof(wire.StateData) == "buffer" then buffer.len(wire.StateData) else 0)
end

function ChunkWireCodec.EstimateDeltaBytes(wire: any): number
	if typeof(wire.OperationData) ~= "buffer" then
		return math.huge
	end
	return 64 + buffer.len(wire.OperationData)
		+ (if typeof(wire.OperationStateData) == "buffer"
			then buffer.len(wire.OperationStateData)
			else 0)
end

return table.freeze(ChunkWireCodec)

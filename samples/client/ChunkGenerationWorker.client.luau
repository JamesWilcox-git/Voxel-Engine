--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local actor = assert(script:GetActor(), "chunk worker must run beneath an Actor")
local resultEvent = actor:WaitForChild("Result") :: BindableEvent
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Terrain = Shared:WaitForChild("Terrain")
local ChunkCoordinates = require(Terrain:WaitForChild("ChunkCoordinates"))
local WorldGeneratorFactory = require(
	Terrain:WaitForChild("WorldGeneratorFactory")
)
local FarTerrainTileBuilder = require(
	Terrain:WaitForChild("FarTerrainTileBuilder")
)

local CELL_COUNT = ChunkCoordinates.CELL_COUNT

-- Requires and generator construction happen in serial before the parallel
-- callback is registered. Every Actor owns an isolated generator/cache.
local worldSeed = assert(
	actor:GetAttribute("WorldSeed"),
	"chunk worker has no world seed"
) :: number
local dimensionId = actor:GetAttribute("DimensionId") or "overworld"
local generator = WorldGeneratorFactory.Create(worldSeed, dimensionId)
local completedChunks = 0
local nextDiagnosticsAt = 64

-- One message carries many chunk jobs as a flat {x, y, z, ...} list. The
-- worker generates them in order until the frame budget is spent and returns
-- the finished prefix in one buffer; the pool re-sends whatever is left.
actor:BindToMessageParallel(
	"GenerateBatch",
	function(batchId: number, coordinates: { number }, budgetSeconds: number)
		local startedAt = os.clock()
		debug.profilebegin("VoxelWorker.GenerateNaturalBatch")
		local requested = #coordinates // 3
		local results = buffer.create(requested * CELL_COUNT)
		local statuses = table.create(requested, 0)
		local completed = 0
		local message: string? = nil
		for index = 0, requested - 1 do
			local succeeded, result = pcall(
				generator.GenerateChunkBuffer,
				generator,
				coordinates[index * 3 + 1],
				coordinates[index * 3 + 2],
				coordinates[index * 3 + 3]
			)
			if succeeded and typeof(result) == "buffer" then
				buffer.copy(results, index * CELL_COUNT, result, 0, CELL_COUNT)
				statuses[index + 1] = 1
			else
				statuses[index + 1] = 2
				message = if succeeded
					then "generator returned no dense chunk"
					else tostring(result)
			end
			completed += 1
			if os.clock() - startedAt >= budgetSeconds then
				break
			end
		end
		debug.profileend()
		local computeSeconds = os.clock() - startedAt
		if completed < requested then
			local trimmed = buffer.create(completed * CELL_COUNT)
			buffer.copy(trimmed, 0, results, 0, completed * CELL_COUNT)
			results = trimmed
		end
		completedChunks += completed
		local diagnostics = nil
		if completedChunks >= nextDiagnosticsAt then
			nextDiagnosticsAt = completedChunks + 64
			diagnostics = {
				HeapKilobytes = gcinfo(),
				HeightCacheColumns = generator.HeightCacheCount or 0,
			}
		end

		task.synchronize()
		resultEvent:Fire(
			"Batch",
			batchId,
			completed,
			statuses,
			results,
			computeSeconds,
			message,
			diagnostics
		)
	end
)

-- Far-terrain tiles can take longer than one frame budget, so each runs in a
-- coroutine that yields at its checkpoints. The pool sends ContinueFarTile
-- until the tile reports Done.
local farJobs: { [number]: thread } = {}
local farSliceStartedAt = 0
local farSliceBudgetSeconds = 0

local function farCheckpoint()
	if os.clock() - farSliceStartedAt >= farSliceBudgetSeconds then
		coroutine.yield()
	end
end

local function stepFarJob(jobId: number, budgetSeconds: number)
	local startedAt = os.clock()
	farSliceStartedAt = startedAt
	farSliceBudgetSeconds = budgetSeconds
	local job = farJobs[jobId]
	local status = "Failed"
	local quads: buffer? = nil
	local quadCount = 0
	local extra: { [string]: any }? = nil
	local message: string? = nil
	if job then
		debug.profilebegin("VoxelWorker.FarTerrainTile")
		local succeeded, first, second, third, fourth, fifth, sixth =
			coroutine.resume(job)
		debug.profileend()
		if not succeeded then
			farJobs[jobId] = nil
			message = tostring(first)
		elseif coroutine.status(job) == "dead" then
			farJobs[jobId] = nil
			status = "Done"
			quads = first
			quadCount = second
			extra = {
				Uvs = third,
				Pixels = fourth,
				Width = fifth,
				Height = sixth,
			}
		else
			status = "Progress"
		end
	else
		message = "unknown far-terrain job"
	end
	local computeSeconds = os.clock() - startedAt
	task.synchronize()
	resultEvent:Fire(
		"FarTile",
		jobId,
		status,
		quads,
		quadCount,
		computeSeconds,
		message,
		extra
	)
end

actor:BindToMessageParallel(
	"StartFarTile",
	function(
		jobId: number,
		originX: number,
		originZ: number,
		cells: number,
		cellSize: number,
		heightStep: number,
		budgetSeconds: number
	)
		farJobs[jobId] = coroutine.create(function()
			return FarTerrainTileBuilder.Build(
				generator,
				originX,
				originZ,
				cells,
				cellSize,
				heightStep,
				farCheckpoint
			)
		end)
		stepFarJob(jobId, budgetSeconds)
	end
)

actor:BindToMessageParallel(
	"ContinueFarTile",
	function(jobId: number, budgetSeconds: number)
		stepFarJob(jobId, budgetSeconds)
	end
)

resultEvent:Fire("Ready")

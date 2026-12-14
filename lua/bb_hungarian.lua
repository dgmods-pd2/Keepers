_G.Keepers = _G.Keepers or {}

local BBHungarian = {}

--- Solves the minimum-cost assignment problem using the Jonker-Volgenant / Hungarian O(n^3) algorithm.
--- @param cost_matrix table 2D array [worker_idx][job_idx] of numeric costs
--- @param n_workers number|nil Number of worker rows (defaults to #cost_matrix)
--- @param n_jobs number|nil Number of job columns (defaults to #cost_matrix[1])
--- @return table Map of worker_idx -> assigned job_idx
function BBHungarian.solve(cost_matrix, n_workers, n_jobs)
	if type(cost_matrix) ~= 'table' then
		return {}
	end

	n_workers = math.max(tonumber(n_workers) or #cost_matrix, 0)
	if n_workers == 0 then
		return {}
	end

	if not n_jobs then
		local first_row = cost_matrix[1]
		n_jobs = type(first_row) == 'table' and #first_row or 0
	end
	n_jobs = math.max(tonumber(n_jobs) or 0, 0)
	if n_jobs == 0 then
		return {}
	end

	local effective_jobs = math.max(n_workers, n_jobs)
	local INF = 1e18

	local u = {}
	local v = {}
	local p = {}
	local way = {}

	for i = 0, n_workers do
		u[i] = 0
	end
	for j = 0, effective_jobs do
		v[j] = 0
		p[j] = 0
	end

	for i = 1, n_workers do
		p[0] = i
		local j0 = 0
		local minv = {}
		local used = {}

		for j = 0, effective_jobs do
			minv[j] = INF
			used[j] = false
			way[j] = 0
		end

		local row = cost_matrix[i] or {}

		repeat
			used[j0] = true
			local i0 = p[j0]
			local row0 = i0 == i and row or (cost_matrix[i0] or {})
			local delta = INF
			local j1 = 0

			for j = 1, effective_jobs do
				if not used[j] then
					local cost = j <= n_jobs and (row0[j] or 0) or 0
					local cur = cost - u[i0] - v[j]
					if cur < minv[j] then
						minv[j] = cur
						way[j] = j0
					end
					if minv[j] < delta then
						delta = minv[j]
						j1 = j
					end
				end
			end

			for j = 0, effective_jobs do
				if used[j] then
					u[p[j]] = u[p[j]] + delta
					v[j] = v[j] - delta
				else
					minv[j] = minv[j] - delta
				end
			end

			j0 = j1
		until p[j0] == 0

		repeat
			local j1 = way[j0]
			p[j0] = p[j1]
			j0 = j1
		until j0 == 0
	end

	local assignment = {}
	for j = 1, n_jobs do
		if p[j] > 0 and p[j] <= n_workers then
			assignment[p[j]] = j
		end
	end

	return assignment
end

Keepers.BBHungarian = BBHungarian
return BBHungarian

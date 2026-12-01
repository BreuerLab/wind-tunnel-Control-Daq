function S = stb_load_centre(src, varargin)
% STB_LOAD_CENTRE  Centre-plane variables of a processed STB case, read
% once and kept in memory until the file changes. For the GUIs' Live
% Calculate, which recomputes the same cases every time a bound changes.
%
%   S = stb_load_centre(C, "y", "z", "Q")
%   S = stb_load_centre(C, "y", "z", "uncTot_phase_avg", "BinMean", "uncTot_phase_avg")
%   stb_load_centre("new_pass")   start of a plot update (see below)
%   stb_load_centre("clear")      empty the cache
%
%   C is a case struct (stb_file_paths / stb_time_avg_case) or a .mat
%   file, as for stb_load; each variable comes from the first of the
%   case's files holding it.
%
%   Arrays with 3 or more dimensions (x planes first: y, z, fields) are
%   cut to the centre x plane, kept as a singleton first dimension
%   ([1 ny nz ...]), so trim_vel_field works on them unchanged. Only that
%   plane is read from disk (matfile partial read; the files are -v7.3).
%   Smaller variables (U, L, U_act, freq_avg, ...) are loaded whole.
%
%   "BinMean", names: those variables are also averaged over the phase
%   bins (dim 4, omitting NaN), all the uncertainty mask uses
%   (unc_mask_region), so the per-bin array isn't kept.
%
%   A missing variable gives a warning and is left out of S, as stb_load.
%   The cache is keyed by file, variable and the file's modification time
%   and size, so a reprocessed case is read again.
%
%   Size limit (MAX_BYTES, 4 GB): when a new variable doesn't fit, the
%   least recently used entries are removed, but only those not used in
%   the current plot update (the GUIs call stb_load_centre("new_pass") at
%   the start of each update). If the current update's own data already
%   fill the cache, the new variable is used but not kept, so one update
%   never removes data it needs itself: a selection larger than the
%   limit keeps as many of its cases as fit and re-reads the rest.
%   Removals and skipped variables are printed when stb_timing is on.

    MAX_BYTES = 4e9;

    % cache: key -> struct(val, bytes, last_use, last_pass)
    persistent cache cache_bytes use_count pass_id skipped_this_pass
    if isempty(cache)
        cache = containers.Map('KeyType', 'char', 'ValueType', 'any');
        cache_bytes = 0;
        use_count = 0;
        pass_id = 1;
        skipped_this_pass = 0;
    end

    if ~isstruct(src) && isscalar(string(src)) && isempty(varargin)
        switch string(src)
            case "clear"
                cache = containers.Map('KeyType', 'char', 'ValueType', 'any');
                cache_bytes = 0;
                skipped_this_pass = 0;
                S = struct();
                return
            case "new_pass"
                if stb_timing()
                    if skipped_this_pass > 0
                        fprintf("[timing] stb_load_centre: last update read %d variables it could not keep (cache full of that update's data)\n", ...
                            skipped_this_pass);
                    end
                    fprintf("[timing] stb_load_centre cache: %.0f MB of %.0f MB in %d entries\n", ...
                        cache_bytes / 1e6, MAX_BYTES / 1e6, cache.Count);
                end
                pass_id = pass_id + 1;
                skipped_this_pass = 0;
                S = struct();
                return
        end
    end

    % names, then optional "BinMean", {names}
    names = string(varargin);
    bin_mean = strings(0);
    k = find(names == "BinMean", 1);
    if ~isempty(k)
        bin_mean = string(varargin{k + 1});
        names = string(varargin([1:k-1, k+2:end]));
    end

    files = stb_case_files(src);
    if isempty(files)
        error("stb_load_centre:notFound", "No processed files for %s.", stb_name(src));
    end

    S = struct();
    timing = stb_timing();
    n_hit = 0;
    for name = names
        t_var = tic;
        file = "";
        for f = files.'
            if ismember(char(name), stb_who_cached(f))
                file = f;
                break
            end
        end
        if file == ""
            warning("stb_load:varNotFound", "Variable '%s' not found in %s.", name, stb_name(src));
            continue
        end

        do_mean = ismember(name, bin_mean);
        info = dir(char(file));
        key = sprintf('%s|%s|%d|%.10f|%d', file, name, do_mean, info(1).datenum, info(1).bytes);
        use_count = use_count + 1;
        if isKey(cache, key)
            e = cache(key);
            e.last_use = use_count;
            e.last_pass = pass_id;
            cache(key) = e;
            S.(name) = e.val;
            n_hit = n_hit + 1;
            continue
        end

        t_read = tic;
        val = read_centre(file, name);
        if do_mean && ndims(val) >= 4
            val = mean(val, 4, "omitnan");
        end
        read_s = toc(t_read);
        S.(name) = val;

        w = whos('val');
        [kept, cache_bytes] = make_room(cache, cache_bytes, w.bytes, MAX_BYTES, pass_id);
        if kept
            cache(key) = struct('val', val, 'bytes', w.bytes, ...
                'last_use', use_count, 'last_pass', pass_id);
            cache_bytes = cache_bytes + w.bytes;
        else
            skipped_this_pass = skipped_this_pass + 1;
        end
        if timing
            note = "";
            if ~kept, note = "  (not kept: cache full of this update's data)"; end
            fprintf("        [timing] stb_load_centre READ %-18s %7.3f s (disk %7.3f s, %6.1f MB) %s%s\n", ...
                name, toc(t_var), read_s, w.bytes / 1e6, stb_name(file), note);
        end
    end
    if timing && n_hit > 0
        fprintf("        [timing] stb_load_centre cache hits: %d of %d variables (%s)\n", ...
            n_hit, numel(names), stb_name(src));
    end

end

% Free room for new_bytes by removing least recently used entries not
% used in this update. false if it can't (the variable isn't kept).
function [ok, cache_bytes] = make_room(cache, cache_bytes, new_bytes, MAX_BYTES, pass_id)
% (cache is a containers.Map, a handle: entries are removed in place)
    ok = true;
    if cache_bytes + new_bytes <= MAX_BYTES
        return
    end
    if new_bytes > MAX_BYTES
        ok = false;
        return
    end
    keys_all = cache.keys;
    n = numel(keys_all);
    last_use = zeros(1, n);
    last_pass = zeros(1, n);
    bytes = zeros(1, n);
    for ii = 1:n
        e = cache(keys_all{ii});
        last_use(ii) = e.last_use;
        last_pass(ii) = e.last_pass;
        bytes(ii) = e.bytes;
    end
    old = find(last_pass < pass_id);
    [~, order] = sort(last_use(old));
    old = old(order);
    % only remove if that makes enough room
    freed_all = cumsum(bytes(old));
    need = cache_bytes + new_bytes - MAX_BYTES;
    m = find(freed_all >= need, 1);
    if isempty(m)
        ok = false;
        return
    end
    remove(cache, keys_all(old(1:m)));
    cache_bytes = cache_bytes - freed_all(m);
    if stb_timing()
        fprintf("        [timing] stb_load_centre cache full: removed %d older entries (%.0f MB), now %.0f MB of %.0f MB\n", ...
            m, freed_all(m) / 1e6, cache_bytes / 1e6, MAX_BYTES / 1e6);
    end
end

% Centre x plane of a 3+ dimensional variable (whole variable otherwise),
% read through matfile so only that plane comes off the disk
function val = read_centre(file, name)
    name = char(name);
    m = matfile(char(file));
    sz = size(m, name);
    if numel(sz) < 3 || sz(1) == 1
        val = m.(name);
        return
    end
    xc = (sz(1) + 1) / 2;
    if xc ~= round(xc)
        error("stb_load_centre:evenPlanes", ...
            "Expected an odd number of planes in %s of %s, got %d", name, stb_name(file), sz(1))
    end
    idx = repmat({':'}, 1, numel(sz));
    idx{1} = xc;
    try
        val = m.(name)(idx{:});
    catch
        % (older non -v7.3 files: read whole, then cut)
        d = load(char(file), name);
        val = d.(name)(idx{:});
    end
end

function S = stb_load_centre(src, varargin)
% STB_LOAD_CENTRE  Centre-plane variables of a processed STB case, read
% once and kept in memory until the file changes. For the GUIs' Live
% Calculate, which recomputes the same cases every time a bound changes.
%
%   S = stb_load_centre(C, "y", "z", "Q")
%   S = stb_load_centre(C, "y", "z", "uncTot_phase_avg", "BinMean", "uncTot_phase_avg")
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
%   and size, so a reprocessed case is read again. It is emptied when it
%   holds more than MAX_BYTES.

    MAX_BYTES = 4e9;

    persistent cache cache_bytes
    if isempty(cache)
        cache = containers.Map('KeyType', 'char', 'ValueType', 'any');
        cache_bytes = 0;
    end

    if ~isstruct(src) && isscalar(string(src)) && string(src) == "clear" && isempty(varargin)
        cache = containers.Map('KeyType', 'char', 'ValueType', 'any');
        cache_bytes = 0;
        S = struct();
        return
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
        if isKey(cache, key)
            S.(name) = cache(key);
            n_hit = n_hit + 1;
            continue
        end

        t_read = tic;
        val = read_centre(file, name);
        read_s = toc(t_read);
        if do_mean && ndims(val) >= 4
            val = mean(val, 4, "omitnan");
        end

        w = whos('val');
        if cache_bytes + w.bytes > MAX_BYTES
            cache = containers.Map('KeyType', 'char', 'ValueType', 'any');
            cache_bytes = 0;
        end
        cache(key) = val;
        cache_bytes = cache_bytes + w.bytes;
        S.(name) = val;
        if timing
            fprintf("        [timing] stb_load_centre READ %-18s %7.3f s (disk %7.3f s, %6.1f MB) %s\n", ...
                name, toc(t_var), read_s, w.bytes / 1e6, stb_name(file));
        end
    end
    if timing && n_hit > 0
        fprintf("        [timing] stb_load_centre cache hits: %d of %d variables (%s)\n", ...
            n_hit, numel(names), stb_name(src));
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

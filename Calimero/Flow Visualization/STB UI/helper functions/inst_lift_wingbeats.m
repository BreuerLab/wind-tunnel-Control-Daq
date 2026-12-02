function W = inst_lift_wingbeats(lift_x, lift_rate, tau, freq, H, phi_eval, image, opts)
% INST_LIFT_WINGBEATS  Time-resolved wake lift of every fully resolved
% wingbeat, from the per-frame lift of the binned STB frames
% (lift_frames, inst_lift_case).
%
%   W = inst_lift_wingbeats(lift_x, lift_rate, tau, freq, H, phi_eval)
%   W = inst_lift_wingbeats(..., image, opts)
%
%   lift_x    - 1 x N  y*omega_x lift of each frame (N), frame order
%   lift_rate - 1 x N  dL/dt of each frame from omega_y (N/s)
%   tau       - 1 x N  wingbeat phase of each frame (cycles, wrapped to
%               [0, 1)), in the phase coordinate the curves are plotted in
%   freq      - wingbeat frequency (Hz)
%   H         - harmonics of the fits (lowered per wingbeat if its frames
%               can't determine them, see lift_vort_fit)
%   phi_eval  - phases (cycles, within [0, 1]) to evaluate the fits at
%   image     - (optional) recording image number of each frame; a jump
%               other than 1 is a gap in the recording
%   opts.min_frac - (optional) a wingbeat needs at least this fraction of
%               the median frames per wingbeat (default 0.8)
%
%   Consecutive frames whose phase falls back (wraps) start a new
%   wingbeat. A wingbeat is used when the frames on both sides of it
%   exist and are contiguous with it (it is fully inside the recording,
%   with no missing frames) and every frame has both lift values.
%   Each used wingbeat gets three fits (lift_vort_fit), evaluated at
%   phi_eval, one column per wingbeat:
%     W.vortX   y*w_x alone      (values)
%     W.vortY   x*w_y alone      (derivatives, mean 0 as for lift.vortY)
%     W.vortXY  w_x & w_y        (values and derivatives together)
%
%   Weights of w_x & w_y: the MEASUREMENT NOISE of the two estimates
%   (W.noise), from the residuals of each wingbeat's frames about its own
%   value-only / rate-only fit, pooled over the wingbeats:
%       noise^2 = sum(residual^2) / sum(frames - unknowns).
%   Real wingbeat-to-wingbeat variation is fitted by each wingbeat's own
%   curve, so it doesn't count as noise (the scatter about the phase
%   average would include it, and it is in both estimates alike). Assumes
%   H harmonics resolve the real lift of one wingbeat.
%
%   Diagnostics (RMS over phi_eval, averaged over the wingbeats), each a
%   1 x 3 row for [y*w_x, x*w_y, w_x & w_y]:
%     W.pred_err - error of one wingbeat's curve from the measurement
%                  noise alone (from the fit covariance)
%     W.spread   - SD across the wingbeats (real variation + noise)
%   so sqrt(spread^2 - pred_err^2) estimates the real wingbeat-to-wingbeat
%   variation (W.real_var). x*w_y has no mean, so its spread is of the
%   curves with their means removed.
%   Also: W.phi / W.val / W.rate (frames of each used wingbeat, cell),
%   W.cycle, W.first_frame, W.H (harmonics used, 3 x wingbeats: value,
%   rate, both), W.num_frames, W.num_skipped.

    if nargin < 7, image = []; end
    if nargin < 8, opts = struct(); end
    if ~isfield(opts, 'min_frac'), opts.min_frac = 0.8; end

    lift_x = double(lift_x(:)');  lift_rate = double(lift_rate(:)');
    tau = double(tau(:)');
    N = numel(tau);
    phi_eval = double(phi_eval(:));

    % ---- wingbeats: phase wraps between consecutive frames ----------------
    cyc = [0, cumsum(diff(tau) < -0.5)];
    % frames that follow a gap: image number jump, or a phase step far
    % larger than usual (a missing frame would show as one)
    dphi = mod(diff(tau), 1);
    step = median(dphi);
    gap_after = dphi > 1.75 * step;                    % between k and k+1
    if numel(image) == N
        gap_after = gap_after | diff(double(image(:)')) ~= 1;
    end
    good = isfinite(lift_x) & isfinite(lift_rate) & isfinite(tau);

    cycles = unique(cyc);
    counts = arrayfun(@(m) nnz(cyc == m), cycles);
    min_frames = max(3, floor(opts.min_frac * median(counts)));

    W.vortX = []; W.vortY = []; W.vortXY = [];
    W.phi = {}; W.val = {}; W.rate = {};
    W.cycle = []; W.first_frame = []; W.H = zeros(3, 0); W.num_frames = [];
    W.num_skipped = 0;

    % ---- pass 1: resolved wingbeats, single-estimate fits, noise ----------
    used = {};
    for m = cycles
        idx = find(cyc == m);
        i1 = idx(1);  i2 = idx(end);
        resolved = i1 > 1 && i2 < N && ...                     % not the first / last wingbeat
            ~gap_after(i1 - 1) && ~gap_after(i2) && ...         % joined to the wingbeats around it
            ~any(gap_after(i1:i2-1)) && ...                     % no missing frames inside
            numel(idx) >= min_frames && all(good(idx));
        if resolved
            used{end+1} = idx; %#ok<AGROW>
        else
            W.num_skipped = W.num_skipped + 1;
        end
    end
    nw = numel(used);
    fx = cell(1, nw);  fy = cell(1, nw);
    ss = zeros(1, 4);   % [ss_val, dof_val, ss_rate, dof_rate]
    for k = 1:nw
        idx = used{k};
        p = tau(idx);  v = lift_x(idx);  r = lift_rate(idx);
        [fx{k}.c, fx{k}.H, ix] = lift_vort_fit(p, v, r, freq, H, "value");
        [fy{k}.c, fy{k}.H, iy] = lift_vort_fit(p, v, r, freq, H, "rate");
        if ix.n_val > ix.K,  ss(1:2) = ss(1:2) + [ix.ss_val,  ix.n_val - ix.K];  end
        if iy.n_rate > iy.K, ss(3:4) = ss(3:4) + [iy.ss_rate, iy.n_rate - iy.K]; end
    end
    W.noise = struct('x', sqrt(ss(1) / max(ss(2), 1)), 'y', sqrt(ss(3) / max(ss(4), 1)));
    if ss(2) == 0 || ss(4) == 0
        warning("inst_lift_wingbeats:noDof", ...
            "H = %d leaves no residual degrees of freedom: noise (and the w_x & w_y weights) unknown, lower H", H);
    end

    % ---- pass 2: combined fits, curves and predicted errors ----------------
    pred = nan(nw, 3);
    E = @(h) harmonic_basis(phi_eval, h);
    pred_rms = @(h, C) sqrt(mean(sum((E(h) * C) .* E(h), 2)));
    for k = 1:nw
        idx = used{k};
        p = tau(idx);  v = lift_x(idx);  r = lift_rate(idx);
        [cb, hb, ib] = lift_vort_fit(p, v, r, freq, H, "both", W.noise);
        % covariances of the single-estimate fits with the same noise
        [~, ~, ix] = lift_vort_fit(p, v, r, freq, fx{k}.H, "value", W.noise);
        [~, ~, iy] = lift_vort_fit(p, v, r, freq, fy{k}.H, "rate", W.noise);
        W.vortX(:, end+1)  = E(fx{k}.H) * fx{k}.c;
        W.vortY(:, end+1)  = E(fy{k}.H) * fy{k}.c;
        W.vortXY(:, end+1) = E(hb) * cb;
        pred(k, :) = [pred_rms(fx{k}.H, ix.cov), pred_rms(fy{k}.H, iy.cov), pred_rms(hb, ib.cov)];
        W.phi{end+1} = p;  W.val{end+1} = v;  W.rate{end+1} = r;
        W.cycle(end+1) = cyc(idx(1));  W.first_frame(end+1) = idx(1);
        W.H(:, end+1) = [fx{k}.H; fy{k}.H; hb];
        W.num_frames(end+1) = numel(idx);
    end

    W.pred_err = mean(pred, 1, "omitnan");
    if nw > 1
        sd = @(V) sqrt(mean(var(V, 0, 2)));
        W.spread = [sd(W.vortX), sd(W.vortY - mean(W.vortY, 1)), sd(W.vortXY)];
    else
        W.spread = nan(1, 3);
    end
    W.real_var = sqrt(max(W.spread.^2 - W.pred_err.^2, 0));
end

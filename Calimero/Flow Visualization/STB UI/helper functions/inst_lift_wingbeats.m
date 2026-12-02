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
%   The two estimates are weighted by their per-frame scatter (W.sig),
%   taken as the RMS residual of value-only / rate-only fits of all frames
%   pooled over the phase (this includes real wingbeat-to-wingbeat
%   variation as well as measurement noise).
%   Also returned: W.phi (per used wingbeat, the frame phases within it,
%   cell), W.val / W.rate (the frame values, cell), W.cycle (wingbeat
%   number in the recording), W.first_frame, W.H (harmonics used, 3 x
%   num wingbeats: value, rate, both), W.num_frames, W.num_skipped.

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

    % ---- per-frame scatter for the weights (all frames pooled) ------------
    [~, ~, ix] = lift_vort_fit(tau(good), lift_x(good), [], freq, H, "value");
    [~, ~, ir] = lift_vort_fit(tau(good), [], lift_rate(good), freq, H, "rate");
    W.sig = struct('x', ix.rms_val, 'y', ir.rms_rate);

    W.vortX = []; W.vortY = []; W.vortXY = [];
    W.phi = {}; W.val = {}; W.rate = {};
    W.cycle = []; W.first_frame = []; W.H = zeros(3, 0); W.num_frames = [];
    W.num_skipped = 0;
    E = @(c, h) harmonic_basis(phi_eval, h) * c;

    for m = cycles
        idx = find(cyc == m);
        i1 = idx(1);  i2 = idx(end);
        resolved = i1 > 1 && i2 < N && ...                     % not the first / last wingbeat
            ~gap_after(i1 - 1) && ~gap_after(i2) && ...         % joined to the wingbeats around it
            ~any(gap_after(i1:i2-1)) && ...                     % no missing frames inside
            numel(idx) >= min_frames && all(good(idx));
        if ~resolved
            W.num_skipped = W.num_skipped + 1;
            continue
        end
        p = tau(idx);  v = lift_x(idx);  r = lift_rate(idx);
        [cx, hx] = lift_vort_fit(p, v, r, freq, H, "value");
        [cy, hy] = lift_vort_fit(p, v, r, freq, H, "rate");
        [cb, hb] = lift_vort_fit(p, v, r, freq, H, "both", W.sig);
        W.vortX(:, end+1)  = E(cx, hx);
        W.vortY(:, end+1)  = E(cy, hy);
        W.vortXY(:, end+1) = E(cb, hb);
        W.phi{end+1} = p;  W.val{end+1} = v;  W.rate{end+1} = r;
        W.cycle(end+1) = m;  W.first_frame(end+1) = i1;
        W.H(:, end+1) = [hx; hy; hb];
        W.num_frames(end+1) = numel(idx);
    end
end

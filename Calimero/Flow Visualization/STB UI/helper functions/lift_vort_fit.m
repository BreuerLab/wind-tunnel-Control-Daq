function [c, H, info] = lift_vort_fit(phi, val, rate, freq, H, mode, sig)
% LIFT_VORT_FIT  Periodic (Fourier) fit of the wake lift over one
% wingbeat from its value (y*omega_x estimate, lift.vortX), its time
% derivative (omega_y estimate, lift.vortY_rate) or both together.
%
%   [c, H, info] = lift_vort_fit(phi, val, rate, freq, H, mode)
%   [c, H, info] = lift_vort_fit(phi, val, rate, freq, H, mode, sig)
%
%   phi  - phase of each sample, cycles (only phi mod 1 matters)
%   val  - lift from y*omega_x at each sample (N)          (modes value, both)
%   rate - dL/dt from omega_y at each sample (N/s)         (modes rate, both)
%   freq - wingbeat frequency (Hz): dL/dphi = rate / freq
%   H    - harmonics wanted; lowered if the samples can't determine them
%   mode - "value": least-squares fit to the values (y*w_x alone)
%          "rate" : fit to the derivatives (x*w_y alone). The derivative
%                   carries no information about the mean, so the mean is
%                   0, as for lift.vortY
%          "both" : both together (Hermite-type fit, w_x & w_y). Each
%                   sample gives 2 equations, so up to twice the harmonics
%                   of a value-only fit can be resolved
%   sig  - (both only) noise SDs used to weight the two kinds of equation:
%          sig.x (N) and sig.y (N/s), scalars or one per sample. Each
%          equation is divided by its SD (inverse-variance weighting).
%          Default: sig.y = 2*pi*freq*sig.x, i.e. the value and the
%          derivative per radian of phase weighted equally
%
%   c    - (2H+1) x 1 coefficients in harmonic_basis order; evaluate
%          with harmonic_basis(phi_eval, H) * c
%   H    - harmonics actually used
%   info - .n_val, .n_rate (equations used), .rms_val (N), .rms_rate (N/s)
%          residuals of the fit
%
% Samples with NaN are left out. Returns c = NaN(...) if nothing can be
% fitted.

    if nargin < 7, sig = struct(); end
    mode = string(mode);
    phi = double(phi(:));
    val = double(val(:));
    rate = double(rate(:));
    if isempty(val), val = nan(size(phi)); end
    if isempty(rate), rate = nan(size(phi)); end

    use_val  = mode == "value" || mode == "both";
    use_rate = mode == "rate"  || mode == "both";
    ok_v = use_val  & isfinite(phi) & isfinite(val);
    ok_r = use_rate & isfinite(phi) & isfinite(rate);
    if ~use_val,  ok_v(:) = false; end
    if ~use_rate, ok_r(:) = false; end
    nv = nnz(ok_v);  nr = nnz(ok_r);

    % harmonics the samples can determine: 2H+1 unknowns for the values,
    % 2H for the derivatives alone (no mean). The highest harmonic that N
    % evenly spaced samples resolve is floor((N-1)/2).
    switch mode
        case "value", Hmax = floor((nv - 1) / 2);
        case "rate",  Hmax = floor((nr - 1) / 2);
        case "both",  Hmax = floor((nv + nr - 1) / 2);
            if nv == 0, Hmax = -1; end   % no mean without values
        otherwise
            error("lift_vort_fit: mode must be ""value"", ""rate"" or ""both"", got ""%s""", mode)
    end
    H = min(round(H), Hmax);
    info = struct('n_val', nv, 'n_rate', nr, 'rms_val', NaN, 'rms_rate', NaN);
    if H < 0 || (mode == "rate" && H < 1)
        H = max(H, 0);
        c = nan(2*H + 1, 1);
        return
    end

    A  = harmonic_basis(phi(ok_v), H);                 % values
    Ad = harmonic_basis(phi(ok_r), H, 1) * freq;       % d/dt (N/s per coef)

    switch mode
        case "value"
            c = lsqminnorm(A, val(ok_v));
        case "rate"
            c = [0; lsqminnorm(Ad(:, 2:end), rate(ok_r))];
        case "both"
            if ~isfield(sig, 'x') || isempty(sig.x), sig.x = 1; end
            if ~isfield(sig, 'y') || isempty(sig.y), sig.y = 2*pi*freq*sig.x; end
            sx = pick(sig.x, ok_v);
            sy = pick(sig.y, ok_r);
            M = [A ./ sx; Ad ./ sy];
            b = [val(ok_v) ./ sx; rate(ok_r) ./ sy];
            c = lsqminnorm(M, b);
    end

    if nv > 0, info.rms_val  = sqrt(mean((A*c  - val(ok_v)).^2)); end
    if nr > 0, info.rms_rate = sqrt(mean((Ad*c - rate(ok_r)).^2)); end
end

% scalar, or the entries of a per-sample vector at the samples used
function s = pick(s, ok)
    s = double(s(:));
    if ~isscalar(s), s = s(ok); end
    s(~isfinite(s) | s <= 0) = median(s(isfinite(s) & s > 0));
end

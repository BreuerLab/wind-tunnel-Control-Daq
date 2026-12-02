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
%   sig  - measurement noise SDs: sig.x (N) of the values and sig.y (N/s)
%          of the rates, scalars or one per sample. "both" divides each
%          equation by its SD (inverse-variance weighting); all modes use
%          them for info.cov. Default: sig.x = 1, sig.y = 2*pi*freq*sig.x
%          (value and derivative per radian of phase weighted equally).
%          Use the measurement noise here, not the scatter about the phase
%          average: real wingbeat-to-wingbeat variation is in both
%          estimates alike and says nothing about which one is noisier.
%
%   c    - (2H+1) x 1 coefficients in harmonic_basis order; evaluate
%          with harmonic_basis(phi_eval, H) * c
%   H    - harmonics actually used
%   info - .n_val, .n_rate   equations used
%          .rms_val (N), .rms_rate (N/s)   RMS residuals
%          .ss_val, .ss_rate  residual sums of squares
%          .K                 unknowns fitted (2H+1, or 2H for "rate")
%          .cov               (2H+1)^2 covariance of c from the noise sig
%                             (measurement noise only)
%
% Samples with NaN are left out. Returns c = NaN(...) if nothing can be
% fitted.

    if nargin < 7, sig = struct(); end
    if ~isfield(sig, 'x') || isempty(sig.x), sig.x = 1; end
    if ~isfield(sig, 'y') || isempty(sig.y), sig.y = 2*pi*freq*sig.x; end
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
    info = struct('n_val', nv, 'n_rate', nr, 'rms_val', NaN, 'rms_rate', NaN, ...
        'ss_val', NaN, 'ss_rate', NaN, 'K', NaN, 'cov', []);
    if H < 0 || (mode == "rate" && H < 1)
        H = max(H, 0);
        c = nan(2*H + 1, 1);
        info.cov = nan(2*H + 1);
        return
    end
    K = 2*H + 1;

    A  = harmonic_basis(phi(ok_v), H);                 % values
    Ad = harmonic_basis(phi(ok_r), H, 1) * freq;       % d/dt (N/s per coef)
    sx = pick(sig.x, ok_v);
    sy = pick(sig.y, ok_r);

    switch mode
        case "value"
            M = A ./ sx;  b = val(ok_v) ./ sx;
            c = lsqminnorm(M, b);
            info.cov = pinv(M' * M);
            info.K = K;
        case "rate"
            M = Ad(:, 2:end) ./ sy;  b = rate(ok_r) ./ sy;
            c = [0; lsqminnorm(M, b)];
            info.cov = zeros(K);
            info.cov(2:end, 2:end) = pinv(M' * M);
            info.K = K - 1;
        case "both"
            M = [A ./ sx; Ad ./ sy];
            b = [val(ok_v) ./ sx; rate(ok_r) ./ sy];
            c = lsqminnorm(M, b);
            info.cov = pinv(M' * M);
            info.K = K;
    end

    if nv > 0
        r = A*c - val(ok_v);
        info.ss_val = sum(r.^2);  info.rms_val = sqrt(mean(r.^2));
    end
    if nr > 0
        r = Ad*c - rate(ok_r);
        info.ss_rate = sum(r.^2);  info.rms_rate = sqrt(mean(r.^2));
    end
end

% scalar, or the entries of a per-sample vector at the samples used
function s = pick(s, ok)
    s = double(s(:));
    if ~isscalar(s), s = s(ok); end
    s(~isfinite(s) | s <= 0) = median(s(isfinite(s) & s > 0));
end

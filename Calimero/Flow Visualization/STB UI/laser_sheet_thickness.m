% laser_sheet_thickness.m
% Estimate the STB laser-slab thickness from the tracked particles, using the
% same per-pulse out-of-plane reconstruction as particle_stats_single_pair.m:
%   x1 = x_mid - u*dt/2,   x2 = x_mid + u*dt/2
%
% Three measures, per pulse. (C) is the one to report; (A) and (B) are kept
% as checks because the tracked population is shaped by more than the light.
%
%   (C) PULSE INTENSITY RATIO (main result). Each track is one particle seen
%       at x1 (pulse 1) and x2 (pulse 2). Its scattering cross-section s is the
%       same in both, so  I2/I1 = [A2*L2(x2)] / [A1*L1(x1)]  does not depend on
%       particle size, and the detection threshold, the pairing requirement and
%       the DaVis volume bounds only decide WHICH positions are sampled, not the
%       value measured there. For Gaussian sheets L_i = exp(-(x-x0)^2/(2 s_i^2)),
%       with x = (x1+x2)/2, D = x2-x1, p = 1/(2 s1^2), q = 1/(2 s2^2):
%         log(I2/I1) = k + (p-q)[(x-x0)^2 + D^2/4] - (p+q) D (x-x0)
%       i.e. linear in [1, x^2, x, x*D, D, D^2]. Least squares on all tracks
%       gives p+q from the x*D term and p-q from the x^2 term, so each pulse's
%       sheet width; x0 = coef(D)/(p+q). The spread of D across the wake makes
%       the x*D term identifiable. An equal-width version (slope of
%       log(I2/I1) vs x is -mean(D)/s^2) is printed as a check.
%       Synthetic tests (clipped volume, threshold, unequal sheets) recovered
%       both 1/e^2 widths to within 1%.
%
%   (A) LASER PROFILE from particle intensity. Scattered light (and so the
%       recorded peak intensity) scales with the local laser fluence, so the
%       particle intensity vs out-of-plane position traces the beam profile.
%       A Gaussian I0*exp(-(x-x0)^2/(2*s^2)) is fitted and reported as
%       FWHM = 2.355*s and the 1/e^2 full width = 4*s (the usual laser-sheet
%       definition).
%       Detection-threshold correction: toward the slab edges the dimmest
%       particles are not detected, so a plain median there is biased high and
%       the fitted sheet comes out too wide (15-25% in synthetic tests). With
%       ~uniform seeding, the detected fraction in a bin is f = n/n_peak, so the
%       q-quantile of ALL particles in that bin is the (1-(1-q)/f)-quantile of
%       the detected ones (valid while f > 1-q). The main estimate fits that
%       corrected q = 0.75 profile; q = 0.5 and the plain median are checks.
%       Assumes detection is ~complete where the count peaks.
%   (B) EFFECTIVE MEASUREMENT DEPTH from the particle count. Seeding is
%       ~uniform, so the count profile shows where the light is bright enough
%       for particles to be detected and tracked: FWHM of the count profile and
%       the widths holding the central 90 / 95 / 99 % of tracks.
%
% Caveats are printed with the results (detection-threshold bias, a fit range
% that is too narrow, and abrupt edges that suggest the DaVis reconstruction
% volume, not the light, is clipping the slab).

clear
close all
cd(fileparts(mfilename('fullpath')));
addpath(genpath('../'))

%% ---- settings ---------------------------------------------------------
% One or more particle sets; all are pooled (same laser, so same slab)
setPaths = [
    "F:\VC7 Data\September\x2\x2_wings_20deg_8Hz\ShakeTheBox 2-pulse.set"
    ];
blocks  = 1:20:600;  % image pairs to pool from each set (spread through the batch)
oop     = 1;         % out-of-plane axis in the analysis frame (x = -z_DaVis)
binW    = 0.25;      % bin width along the out-of-plane axis (mm)
minN    = 30;        % min particles in a bin to use its intensity statistics
fitFrac = 0.3;       % core fit: only bins with count >= fitFrac * peak count
qMain   = 0.75;      % population quantile for the threshold-corrected profile
satLvl  = [];        % camera saturation in raw counts, if known (e.g. 4095); [] = skip

%% ---- load and pool ----------------------------------------------------
xP = {[], []};   IP = {[], []};
for s = 1:numel(setPaths)
    P  = loadSTBParticles(setPaths(s), blocks);
    D  = P.data;                                    % [x y z u v w I1 I2 trackID block]
    tt = P.info.times(D(:, 10), :);                 % per-particle pulse times
    dt = tt(:, 2) - tt(:, 1);                       % s
    half = D(:, oop + 3) .* dt/2 * 1e3;             % mm
    xP{1} = [xP{1}; D(:, oop) - half];   IP{1} = [IP{1}; D(:, 7)];
    xP{2} = [xP{2}; D(:, oop) + half];   IP{2} = [IP{2}; D(:, 8)];
    fprintf('%s: %d tracks from %d blocks\n', setPaths(s), size(D, 1), numel(blocks));
end
ok = isfinite(xP{1}) & isfinite(xP{2}) & isfinite(IP{1}) & isfinite(IP{2}) & IP{1} > 0 & IP{2} > 0;
if ~isempty(satLvl)
    satFracAll = [mean(IP{1} >= satLvl) mean(IP{2} >= satLvl)];
    ok = ok & IP{1} < satLvl & IP{2} < satLvl;   % ratio is meaningless when clipped
end
for p = 1:2
    xP{p} = xP{p}(ok);   IP{p} = IP{p}(ok);     % same mask: rows stay paired
end

edges = floor(min([xP{1}; xP{2}])) : binW : ceil(max([xP{1}; xP{2}]));
ctrs  = edges(1:end-1) + binW/2;
axName = 'xyz';

%% ---- analyse each pulse -----------------------------------------------
R = struct();
for p = 1:2
    x = xP{p};   I = IP{p};
    n  = histcounts(x, edges);
    nS = movmean(n, 5);                              % light smoothing for FWHM

    % (B) effective depth from particle count
    R(p).nTracks = numel(x);
    R(p).countFWHM = halfMaxWidth(ctrs, nS);
    pc = prctile(x, [5 95 2.5 97.5 0.5 99.5]);
    R(p).w90 = pc(2) - pc(1);
    R(p).w95 = pc(4) - pc(3);
    R(p).w99 = pc(6) - pc(5);
    R(p).countCentre = mean(x);
    R(p).edgeFall = edgeFalloff(ctrs, nS);           % mm from 50% to 5% of peak, [lo hi]

    % (A) laser profile from intensity
    idx = discretize(x, edges);
    med = nan(1, numel(ctrs));
    for k = 1:numel(ctrs)
        v = I(idx == k);
        if numel(v) >= minN
            med(k) = median(v);
        end
    end
    % threshold-corrected quantile profiles (detected fraction f = n/n_peak)
    f = nS / max(nS);
    qc = @(qq) corrQuantile(I, idx, n, f, qq, minN);
    qMainProf = qc(qMain);
    q50Prof   = qc(0.5);

    useMain = ~isnan(qMainProf);
    use50   = ~isnan(q50Prof);
    useAll  = ~isnan(med);
    useCore = useAll & n >= fitFrac * max(n);
    [A, x0, sg]    = fitGauss(ctrs(useMain), qMainProf(useMain));
    [A5, x05, sg5] = fitGauss(ctrs(use50),   q50Prof(use50));
    [Am, x0m, sgm] = fitGauss(ctrs(useAll),  med(useAll));
    [Ac, x0c, sgc] = fitGauss(ctrs(useCore), med(useCore));

    R(p).sig     = sg;   R(p).x0 = x0;   R(p).A = A;
    R(p).sig50   = sg5;  R(p).x050 = x05;  R(p).A50 = A5;
    R(p).sigMed  = sgm;  R(p).x0Med = x0m;  R(p).Amed = Am;
    R(p).sigCore = sgc;  R(p).x0Core = x0c;  R(p).Acore = Ac;
    R(p).fitSpan = [min(ctrs(useMain)) max(ctrs(useMain))];
    R(p).prof = qMainProf;  R(p).med = med;  R(p).n = n;  R(p).nS = nS;
    if ~isempty(satLvl)
        R(p).satFrac = satFracAll(p);
    end
end

%% ---- (C) pulse intensity ratio -----------------------------------------
xm = (xP{1} + xP{2})/2;                 % mm
dl = xP{2} - xP{1};                     % mm, per-track out-of-plane displacement
lr = log(IP{2} ./ IP{1});
% trim gross outliers (mis-assigned intensities) at 5 scaled MADs
madr = 1.4826 * median(abs(lr - median(lr)));
keepC = abs(lr - median(lr)) < 5*madr;
xm = xm(keepC);  dl = dl(keepC);  lr = lr(keepC);

X = [ones(size(xm)) xm.^2 xm xm.*dl dl dl.^2];
beta = X \ lr;
pq  = -beta(4);                          % p + q
pmq =  beta(2);                          % p - q
C.p = (pq + pmq)/2;   C.q = (pq - pmq)/2;
C.x0 = beta(5) / pq;
C.ok = C.p > 0 && C.q > 0;
if C.ok
    C.sig = [1/sqrt(2*C.p) 1/sqrt(2*C.q)];
else
    C.sig = [NaN NaN];
end
% conditioning of the x*D term: correlation of x*D with x (1 = unidentifiable)
cc = corrcoef(xm.*dl, xm);  C.collin = abs(cc(1, 2));
C.Dmean = mean(dl);  C.Dstd = std(dl);

% binned profile and equal-width check
idxC = discretize(xm, edges);
C.med = nan(1, numel(ctrs));  C.n = zeros(1, numel(ctrs));
for k = 1:numel(ctrs)
    v = lr(idxC == k);  C.n(k) = numel(v);
    if C.n(k) >= minN, C.med(k) = median(v); end
end
okb = ~isnan(C.med);
W = sqrt(C.n(okb))';
lin = ([ones(nnz(okb),1) ctrs(okb)'] .* W) \ (C.med(okb)' .* W);
C.sigEq = sqrt(-C.Dmean / lin(2));
C.lin = lin;
qd = ([ones(nnz(okb),1) ctrs(okb)' ctrs(okb)'.^2] .* W) \ (C.med(okb)' .* W);
C.quad = qd;

%% ---- report -----------------------------------------------------------
fprintf('\n================ LASER SHEET THICKNESS ================\n');
fprintf('Out-of-plane axis: %s (analysis frame), bin %.2f mm\n\n', axName(oop), binW);
fprintf('%-44s %9s %9s %9s\n', '', 'Pulse 1', 'Pulse 2', 'Mean');
row = @(lbl, a, b) fprintf('%-44s %9.2f %9.2f %9.2f\n', lbl, a, b, (a + b)/2);

fprintf('(C) MAIN RESULT: sheet profile from pulse-2/pulse-1 intensity ratio\n');
fprintf('  (%d tracks, displacement D = %.2f +/- %.2f mm, |corr(x*D, x)| = %.3f)\n', ...
        numel(lr), C.Dmean, C.Dstd, C.collin);
if C.ok
    row('  sigma (mm)',                      C.sig(1), C.sig(2));
    row('  FWHM = 2.355 sigma (mm)',         2.355*C.sig(1), 2.355*C.sig(2));
    row('  1/e^2 full width = 4 sigma (mm)', 4*C.sig(1), 4*C.sig(2));
    fprintf('%-44s %9.2f\n', '  sheet centre x0 (mm)', C.x0);
else
    fprintf('  full model gave a non-physical width (p = %.3g, q = %.3g); use the equal-width check\n', C.p, C.q);
end
fprintf('%-44s %9.2f\n', '  check: equal-width fit, 1/e^2 (mm)', 4*C.sigEq);

fprintf('\n(A) Laser profile, Gaussian fit to threshold-corrected %d%% intensity quantile\n', round(100*qMain));
fprintf('  (biased narrow: pairing and volume losses are treated as dim particles)\n');
row('  centre x0 (mm)',                 R(1).x0,  R(2).x0);
row('  sigma (mm)',                     R(1).sig, R(2).sig);
row('  FWHM = 2.355 sigma (mm)',        2.355*R(1).sig, 2.355*R(2).sig);
row('  1/e^2 full width = 4 sigma (mm)', 4*R(1).sig, 4*R(2).sig);
fprintf('  checks:\n');
row('    1/e^2 width, corrected median (mm)', 4*R(1).sig50, 4*R(2).sig50);
row('    1/e^2 width, plain median, uncorrected (mm)', 4*R(1).sigMed, 4*R(2).sigMed);
row('    1/e^2 width, plain median, core bins (mm)', 4*R(1).sigCore, 4*R(2).sigCore);

fprintf('\n(B) Effective measurement depth from particle count (tracked pairs only)\n');
row('  FWHM of count profile (mm)',     R(1).countFWHM, R(2).countFWHM);
row('  width holding central 90% (mm)', R(1).w90, R(2).w90);
row('  width holding central 95% (mm)', R(1).w95, R(2).w95);
row('  width holding central 99% (mm)', R(1).w99, R(2).w99);
row('  count-weighted centre (mm)',     R(1).countCentre, R(2).countCentre);

fprintf('\n---- caveats ----\n');
if C.collin > 0.995
    fprintf(['(C): x*D is almost collinear with x (D barely varies), so the two pulse widths are ' ...
             'poorly separated; quote the equal-width value.\n']);
end
if C.ok && abs(4*mean(C.sig) - 4*C.sigEq) / (4*C.sigEq) > 0.15
    fprintf('(C): full-model mean width and equal-width check differ by more than 15%%; quote the range.\n');
end
lo = min([xP{1}; xP{2}]);  hi = max([xP{1}; xP{2}]);
fprintf('Particle positions span %.2f to %.2f mm (%.2f mm); hard cut-offs there are the DaVis volume.\n', ...
        lo, hi, hi - lo);
for p = 1:2
    span = diff(R(p).fitSpan);
    if span < 2*R(p).sig
        fprintf(['Pulse %d: intensity data only span %.1f mm, < 2 sigma (%.1f mm): the profile is ' ...
                 'nearly flat over the detected region, so the Gaussian width is an extrapolation. ' ...
                 'Quote (B) as the measured depth and (A) as approximate.\n'], p, span, 2*R(p).sig);
    end
    if any(R(p).edgeFall < 2*binW)
        fprintf(['Pulse %d: the count drops from 50%% to 5%% of peak within %.2f / %.2f mm (low / high side). ' ...
                 'An edge that sharp usually means the DaVis reconstruction volume, not the light, ' ...
                 'clips the slab: compare with the volume depth set in DaVis.\n'], p, R(p).edgeFall);
    end
    rel = abs(R(p).sig50 - R(p).sig) / R(p).sig;
    if rel > 0.1
        fprintf(['Pulse %d: corrected 75%% and 50%% quantile fits differ by %.0f%%: the uniform-seeding / ' ...
                 'complete-detection-at-peak assumptions are not holding well; quote the range.\n'], p, 100*rel);
    end
    if isfield(R(p), 'satFrac') && R(p).satFrac > 0.01
        fprintf('Pulse %d: %.1f%% of particles at or above saturation; the profile peak is flattened.\n', ...
                p, 100*R(p).satFrac);
    end
end
fprintf('Pulse offset (x0 pulse 2 - pulse 1): %.2f mm\n', R(2).x0 - R(1).x0);

%% ---- figures ----------------------------------------------------------
cols = [0 0.447 0.741; 0.85 0.325 0.098];
xx = linspace(edges(1), edges(end), 400);
gfun = @(x, A, x0, s) A*exp(-(x - x0).^2/(2*s^2));

figure('Name', 'Laser sheet thickness', 'Color', 'w', 'Position', [100 100 1500 420]);
tiledlayout(1, 3, 'TileSpacing', 'compact');

nexttile; hold on
plot(ctrs, C.med, 'ko', 'MarkerSize', 3, 'DisplayName', 'median log(I_2/I_1)');
plot(xx, C.lin(1) + C.lin(2)*xx, 'k-', 'DisplayName', ...
     sprintf('linear (equal width): 1/e^2 = %.1f mm', 4*C.sigEq));
plot(xx, C.quad(1) + C.quad(2)*xx + C.quad(3)*xx.^2, 'k--', 'DisplayName', 'quadratic');
if C.ok
    title(sprintf('(C) Pulse ratio: 1/e^2 = %.1f / %.1f mm', 4*C.sig));
else
    title('(C) Pulse intensity ratio');
end
xlim([edges(1) edges(end)]);
xlabel(sprintf('%s_{mid} (mm)', axName(oop))); ylabel('log(I_2 / I_1)');
legend('Location', 'best'); grid on; box on

nexttile; hold on
for p = 1:2
    plot(ctrs, R(p).prof, 'o', 'MarkerSize', 3, 'Color', cols(p,:), ...
         'DisplayName', sprintf('Pulse %d corrected q%d', p, round(100*qMain)));
    plot(xx, gfun(xx, R(p).A, R(p).x0, R(p).sig), '-', 'Color', cols(p,:), 'LineWidth', 1.5, ...
         'DisplayName', sprintf('fit: 1/e^2 = %.1f mm', 4*R(p).sig));
    plot(ctrs, R(p).med, '.', 'Color', 0.6*cols(p,:) + 0.4, ...
         'DisplayName', sprintf('Pulse %d plain median', p));
    xline(R(p).x0 + [-2 2]*R(p).sig, '--', 'Color', cols(p,:), 'HandleVisibility', 'off');
end
xlabel(sprintf('%s (mm)', axName(oop))); ylabel('Particle intensity (raw)');
title('(A) Laser profile from intensity'); legend('Location', 'best'); grid on; box on

nexttile; hold on
for p = 1:2
    stairs(edges, [R(p).n R(p).n(end)], 'Color', cols(p,:), 'LineWidth', 1, ...
           'DisplayName', sprintf('Pulse %d', p));
    pc = prctile(xP{p}, [2.5 97.5]);
    xline(pc, ':', 'Color', cols(p,:), 'HandleVisibility', 'off');
end
xlabel(sprintf('%s (mm)', axName(oop))); ylabel(sprintf('Tracks per %.2f mm bin', binW));
title('(B) Track count (dotted: central 95%)'); legend('Location', 'best'); grid on; box on

%% ---- local functions --------------------------------------------------
function [A, x0, s] = fitGauss(xc, y)
    % least-squares Gaussian (no offset) with fminsearch, no toolbox needed
    xc = xc(:);  y = y(:);
    [A0, k] = max(y);
    s0 = sqrt(sum(y .* (xc - xc(k)).^2) / sum(y));
    f = @(q) sum((q(1) * exp(-(xc - q(2)).^2 / (2*exp(q(3))^2)) - y).^2);
    q = fminsearch(f, [A0 xc(k) log(max(s0, 0.5))], ...
                   optimset('MaxFunEvals', 2e4, 'MaxIter', 2e4, 'TolX', 1e-6));
    A = q(1);  x0 = q(2);  s = exp(q(3));
end

function prof = corrQuantile(I, idx, n, f, q, minN)
    % q-quantile of the full (detected + undetected) population per bin,
    % assuming the undetected particles are the dimmest ones
    prof = nan(1, numel(n));
    for k = 1:numel(n)
        if n(k) >= minN && f(k) > (1 - q) + 0.05
            prof(k) = prctile(I(idx == k), 100 * (1 - (1 - q) / min(f(k), 1)));
        end
    end
end

function w = halfMaxWidth(x, y)
    % full width at half maximum, linear interpolation at each crossing
    [m, k] = max(y);  h = m/2;
    i1 = find(y(1:k) < h, 1, 'last');
    i2 = k - 1 + find(y(k:end) < h, 1, 'first');
    if isempty(i1) || isempty(i2), w = NaN; return; end
    xl = interp1(y(i1:i1+1), x(i1:i1+1), h);
    xr = interp1(y(i2-1:i2), x(i2-1:i2), h);
    w = xr - xl;
end

function d = edgeFalloff(x, y)
    % distance on each side over which the count falls from 50% to 5% of peak
    [m, k] = max(y);
    d = nan(1, 2);
    lo = y(1:k);  hi = y(k:end);  xlo = x(1:k);  xhi = x(k:end);
    a = find(lo < 0.5*m, 1, 'last');  b = find(lo < 0.05*m, 1, 'last');
    if ~isempty(a) && ~isempty(b), d(1) = xlo(a) - xlo(b); end
    a = find(hi < 0.5*m, 1, 'first'); b = find(hi < 0.05*m, 1, 'first');
    if ~isempty(a) && ~isempty(b), d(2) = xhi(b) - xhi(a); end
end

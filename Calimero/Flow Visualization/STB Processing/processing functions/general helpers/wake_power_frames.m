function P = wake_power_frames(F, density)
% WAKE_POWER_FRAMES  Wake power (flux of the perturbation kinetic energy
% through the measurement plane) of each instantaneous frame, for the
% before-averaging (BA) wake power power_before_avg. Averaged over frames
% it includes the frame-to-frame fluctuations that the power of the
% averaged field (power, calc_secondary_vals_common) leaves out.
%
%   P = wake_power_frames(F, density)
%
%   F       - trimmed wake field (prepare_STB_wake_field): F.y, F.z the
%             recentred half plane y >= y_cen in units of L, F.u, F.v,
%             F.w / U with frames along the 3rd dimension (x points
%             upstream, freestream u = -1)
%   density - air density (kg/m^3), as used for the forces
%   P       - 1 x frames, same convention as the stored power:
%               P = rho * int_half |u'/U|^2 (-u/U) d(y/L) d(z/L)
%             with u' = (u + U, v, w); the 1/2 of the KE and the 2 wings
%             cancel. timeAvg_UI's scale_wake_energy turns it into mW or a
%             coefficient.
%
%   Holes (NaN) in each frame are filled by regionfill (nanRegionFill), as
%   calc_secondary_vals_common fills the averaged velocity. No uncertainty
%   mask, like the stored power.

u = nanRegionFill(F.u);
v = nanRegionFill(F.v);
w = nanRegionFill(F.w);

integrand = ((u + 1).^2 + v.^2 + w.^2) .* -u;
y_arr = F.y(:, 1);
z_arr = F.z(1, :);
P = density * squeeze(trapz(z_arr, trapz(y_arr, integrand, 1), 2));
P = reshape(P, 1, []);
end

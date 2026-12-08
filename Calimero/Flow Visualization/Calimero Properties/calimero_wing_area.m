function S = calimero_wing_area()
    % Planform area of ONE of Calimero's wings (m^2). Force / moment
    % coefficients of the whole robot use both wings, S_ref = 2 * S:
    % C_F = F / (1/2 rho U_inf^2 S_ref), C_M = M / (1/2 rho U_inf^2 S_ref c)
    % with c the chord (L in the STB files), as in non_dimensionalize_data.
    % Used by Normalize Y-axis in timeAvg_UI and phaseAvg_UI and by
    % get_PIV_force.
    S = 12000e-6; % 12,000 mm^2, single wing
end

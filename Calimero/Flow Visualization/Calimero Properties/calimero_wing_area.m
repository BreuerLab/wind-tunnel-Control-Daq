function S = calimero_wing_area()
    % Reference wing area of Calimero (m^2) for force / moment
    % coefficients, C_F = F / (1/2 rho U_inf^2 S) and
    % C_M = M / (1/2 rho U_inf^2 S c) with c the chord (L in the STB files).
    % Used by Normalize Y-axis in timeAvg_UI and phaseAvg_UI.
    S = 12000e-6; % 12,000 mm^2
end

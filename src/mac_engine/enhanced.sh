#!/bin/bash
# Keep gameplay, controls and audio identical to the baseline.
set -eu
sed -E 's/^window_width = .*/window_width = 1440/;s/^window_height = .*/window_height = 900/;s/^msaa_samples = .*/msaa_samples = 4/;s/^pgxp_texcorr = .*/pgxp_texcorr = 1/' src/mac_engine/engine.ini

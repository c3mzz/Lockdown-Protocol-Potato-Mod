LOCKDOWN Protocol - Potato Laptop Optimizer
===========================================

HOW TO USE (for your friend):
1. Zip the entire "PotatoOptimizer" folder and send it to your friend.
2. Unzip it anywhere (or inside their LOCKDOWN Protocol game folder).
3. Close LOCKDOWN Protocol if it is running.
4. Double-click "Run_Potato_Optimizer.bat".
5. Start with:
   - Option [1] Apply BALANCED Potato Config (recommended first)
   - Option [4] Create DX11 Desktop Shortcut
     (OR in Steam: Right-click LOCKDOWN Protocol -> Properties -> Launch Options -> type: -dx11)
6. Launch the game with DX11 and check FPS!

IF STILL TOO LOW FPS:
- Run "Run_Potato_Optimizer.bat" again and choose Option [2] EXTREME Potato Config.
- Optional: Choose Option [3] Install Ultra-Potato Lua Mod.
  The script automatically downloads the latest official UE4SS from GitHub,
  disables the debug console window, and installs PotatoMod (disables dynamic
  shadows, fog, and Niagara particles at runtime; press F8 in-game to re-apply).
  (Tip: If your friend has no internet, drop any UE4SS_v*.zip into this folder
  and Option [3] will install it offline automatically.)

HOW TO UNDO EVERYTHING:
- Run "Run_Potato_Optimizer.bat" and choose Option [5] Restore Original Settings.
  This restores your original config files from backup, removes the desktop
  shortcut, and removes the Lua mod if installed.
- If you added -dx11 in Steam Launch Options, remove it from Steam Properties.

# Trimr symbol-only branding

Current app asset: `logo.png`. Android launcher icons and iOS AppIcon sizes are
generated with `powershell -ExecutionPolicy Bypass -File tool/generate_app_icons.ps1`.
The previous `logo.jpg` is retained as the original reference and is no longer
bundled or referenced by the app.

Prepared with the built-in image_gen tool from the user's supplied logo.

Prompt: Prepare this exact supplied Trimr symbol-only logo as a square app icon
asset. Preserve the turquoise filmstrip T symbol, including its silhouette,
holes, blade and subtle shadow. Preserve the charcoal dark gradient background.
Center the complete symbol in a square with comfortable padding. No text,
lettering or new elements. Match the supplied image faithfully.

Refinement prompt: Replace all white outer corners with matching dark charcoal
gradient background extending fully to all four square corners. No rounded
rectangle, white or border. Preserve the turquoise symbol and internal details.

Launcher icon updates require rebuilding/reinstalling the app; hot reload only
updates Flutter content. Do not uninstall the app, since drafts are stored locally.

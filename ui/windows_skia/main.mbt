///|
fn main {
  @windows_subsystem.enable()
  @app.start_shell()
  let runtime = @runtime.new_program_with_dimensions(
    program=@app.program(),
    width=1120.0,
    height=880.0,
  )
  @apphost.run_app("kb — Klein Bottle", runtime)
  .render_all(
    @render_skia.from_env(platform=@render_skia.NativeGpuPlatform::Windows),
  )
  .backend(@platform_host.entry())
  .run()
  @app.stop_shell()
}

///|
fn rp(rect : @core.Rect, x : Double, y : Double) -> @core.Point {
  @core.Point::new(
    x=rect.origin.x + rect.size.width * x,
    y=rect.origin.y + rect.size.height * y,
  )
}

///|
fn droplet_verbs(rect : @core.Rect, scale : Double) -> Array[@core.PathVerb] {
  let cx = 0.55
  let cy = 0.60
  let p = fn(x : Double, y : Double) {
    rp(rect, cx + (x - cx) * scale, cy + (y - cy) * scale)
  }
  [
    @core.PathVerb::MoveTo(p(0.28, 0.14)),
    @core.PathVerb::CubicTo(p(0.40, 0.29), p(0.79, 0.38), p(0.79, 0.61)),
    @core.PathVerb::CubicTo(p(0.79, 0.78), p(0.68, 0.88), p(0.55, 0.88)),
    @core.PathVerb::CubicTo(p(0.42, 0.88), p(0.31, 0.78), p(0.31, 0.61)),
    @core.PathVerb::CubicTo(p(0.31, 0.43), p(0.31, 0.28), p(0.28, 0.14)),
    @core.PathVerb::Close,
  ]
}

///|
fn circle_verbs(cx : Double, cy : Double, r : Double) -> Array[@core.PathVerb] {
  let k = 0.5522847498307936 * r
  [
    @core.PathVerb::MoveTo(@core.Point::new(x=cx, y=cy - r)),
    @core.PathVerb::CubicTo(
      @core.Point::new(x=cx + k, y=cy - r),
      @core.Point::new(x=cx + r, y=cy - k),
      @core.Point::new(x=cx + r, y=cy),
    ),
    @core.PathVerb::CubicTo(
      @core.Point::new(x=cx + r, y=cy + k),
      @core.Point::new(x=cx + k, y=cy + r),
      @core.Point::new(x=cx, y=cy + r),
    ),
    @core.PathVerb::CubicTo(
      @core.Point::new(x=cx - k, y=cy + r),
      @core.Point::new(x=cx - r, y=cy + k),
      @core.Point::new(x=cx - r, y=cy),
    ),
    @core.PathVerb::CubicTo(
      @core.Point::new(x=cx - r, y=cy - k),
      @core.Point::new(x=cx - k, y=cy - r),
      @core.Point::new(x=cx, y=cy - r),
    ),
    @core.PathVerb::Close,
  ]
}

///|
fn solid(c : @core.Color) -> @core.Brush {
  @core.Brush::solid(c)
}

///|
fn fill_round_rect(
  ctx : @paint.PaintContext,
  rect : @core.Rect,
  x : Double,
  y : Double,
  w : Double,
  h : Double,
  r : Double,
  color : @core.Color,
) -> Unit {
  let d = if rect.size.width < rect.size.height {
    rect.size.width
  } else {
    rect.size.height
  }
  @paint.fill_rounded_rect(
    ctx,
    @core.RoundedRect::new(
      rect=@core.Rect::new(
        x=rect.origin.x + rect.size.width * x,
        y=rect.origin.y + rect.size.height * y,
        width=rect.size.width * w,
        height=rect.size.height * h,
      ),
      radius=r * d,
    ),
    solid(color),
  )
}

///|
fn draw_state_logo(
  ctx : @paint.PaintContext,
  rect : @core.Rect,
  state : KbState,
) -> Unit {
  let base = state_base_color(state)
  let d = if rect.size.width < rect.size.height {
    rect.size.width
  } else {
    rect.size.height
  }
  // soft glow
  let glow = @core.PathSpec::new(
    verbs=droplet_verbs(rect, 1.12),
    fill=Some(solid(base.with_alpha(0.22))),
  )
  @paint.draw_path(ctx, glow)
  // listening rings behind the droplet
  if state_key(state) == "listening" {
    let center = rp(rect, 0.55, 0.61)
    let ring1 = @core.PathSpec::new(
      verbs=circle_verbs(center.x, center.y, 0.43 * d),
      stroke=Some(solid(base.with_alpha(0.55))),
      stroke_width=0.022 * d,
    )
    @paint.draw_path(ctx, ring1)
    let ring2 = @core.PathSpec::new(
      verbs=circle_verbs(center.x, center.y, 0.52 * d),
      stroke=Some(solid(base.with_alpha(0.28))),
      stroke_width=0.018 * d,
    )
    @paint.draw_path(ctx, ring2)
  }
  // droplet with vertical gradient
  let light = @core.Color::rgba(
    r=base.r + (1.0 - base.r) * 0.28,
    g=base.g + (1.0 - base.g) * 0.28,
    b=base.b + (1.0 - base.b) * 0.28,
  )
  let dark = @core.Color::rgba(
    r=base.r * 0.80,
    g=base.g * 0.80,
    b=base.b * 0.80,
  )
  let fill = @core.Brush::linear_gradient(
    start=rp(rect, 0.45, 0.25),
    end=rp(rect, 0.60, 0.90),
    start_color=light,
    end_color=dark,
  )
  let body = @core.PathSpec::new(
    verbs=droplet_verbs(rect, 1.0),
    fill=Some(fill),
  )
  @paint.draw_path(ctx, body)
  // default shine
  let shine_center = rp(rect, 0.44, 0.46)
  let shine = @core.PathSpec::new(
    verbs=circle_verbs(shine_center.x, shine_center.y, 0.035 * d),
    fill=Some(solid(@core.Color::white().with_alpha(0.36))),
  )
  @paint.draw_path(ctx, shine)
  let white = @core.Color::white().with_alpha(0.94)
  match state {
    Idle => ()
    Listening => {
      let c = rp(rect, 0.55, 0.64)
      let dot = @core.PathSpec::new(
        verbs=circle_verbs(c.x, c.y, 0.04 * d),
        fill=Some(solid(@core.Color::white().with_alpha(0.86))),
      )
      @paint.draw_path(ctx, dot)
    }
    Thinking => {
      // white crescent shimmer
      let c1 = rp(rect, 0.55, 0.645)
      let moon = @core.PathSpec::new(
        verbs=circle_verbs(c1.x, c1.y, 0.105 * d),
        fill=Some(solid(@core.Color::white().with_alpha(0.92))),
      )
      @paint.draw_path(ctx, moon)
      let c2 = rp(rect, 0.585, 0.605)
      let cut = @core.PathSpec::new(
        verbs=circle_verbs(c2.x, c2.y, 0.085 * d),
        fill=Some(solid(base)),
      )
      @paint.draw_path(ctx, cut)
    }
    Working => fill_round_rect(ctx, rect, 0.455, 0.615, 0.19, 0.06, 0.03, white)
    Paused => {
      fill_round_rect(ctx, rect, 0.455, 0.52, 0.055, 0.22, 0.025, white)
      fill_round_rect(ctx, rect, 0.59, 0.52, 0.055, 0.22, 0.025, white)
    }
    SearchError => {
      fill_round_rect(ctx, rect, 0.522, 0.47, 0.056, 0.195, 0.028, white)
      let c = rp(rect, 0.55, 0.75)
      let dot = @core.PathSpec::new(
        verbs=circle_verbs(c.x, c.y, 0.035 * d),
        fill=Some(solid(white)),
      )
      @paint.draw_path(ctx, dot)
    }
    Done => {
      let check = @core.PathSpec::new(
        verbs=[
          @core.PathVerb::MoveTo(rp(rect, 0.445, 0.645)),
          @core.PathVerb::LineTo(rp(rect, 0.525, 0.725)),
          @core.PathVerb::LineTo(rp(rect, 0.665, 0.555)),
        ],
        stroke=Some(solid(white)),
        stroke_width=0.06 * d,
        stroke_cap=Some(@core.StrokeCap::Round),
        stroke_join=Some(@core.StrokeJoin::Round),
      )
      @paint.draw_path(ctx, check)
    }
  }
}

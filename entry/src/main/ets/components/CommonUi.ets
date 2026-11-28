/** 设计系统基础组件：6vp 微状态点、chevron、分组、列表行、胶囊按钮、分段器。 */

@ComponentV2
export struct StatusDot {
  /** online | warning | danger | muted | primary */
  @Param tone: string = 'online';
  @Param pulsing: boolean = false;
  @Param dotSize: number = 6;

  private toneColor(): Resource {
    if (this.tone === 'warning') return $r('app.color.dot_warning');
    if (this.tone === 'danger') return $r('app.color.dot_danger');
    if (this.tone === 'muted') return $r('app.color.text_muted');
    if (this.tone === 'primary') return $r('app.color.text_primary');
    return $r('app.color.dot_online');
  }

  build() {
    Row()
      .width(this.dotSize)
      .height(this.dotSize)
      .borderRadius(this.dotSize / 2)
      .backgroundColor(this.toneColor())
      .opacity(this.pulsing ? 0.55 : 1)
      .animation({
        duration: 1400,
        curve: Curve.EaseInOut,
        iterations: -1,
        playMode: PlayMode.Alternate
      })
  }
}

@ComponentV2
export struct Chevron {
  build() {
    Image($r('app.media.ic_chevron_right'))
      .width(16)
      .height(16)
      .fillColor($r('app.color.text_muted'))
  }
}

@ComponentV2
export struct SectionHeader {
  @Param title: string = '';
  @Param trailing: string = '';
  @Param inset: number = 20;
  @Param onTap: () => void = () => {};

  build() {
    Row() {
      Text(this.title)
        .fontSize(13)
        .fontColor($r('app.color.text_secondary'))
      Blank()
      if (this.trailing) {
        Text(this.trailing)
          .fontSize(12)
          .fontColor($r('app.color.text_muted'))
      }
    }
    .width('100%')
    .padding({ left: this.inset, right: this.inset, top: 14, bottom: 6 })
    .onClick(() => this.onTap())
  }
}

@ComponentV2
export struct GroupCard {
  @BuilderParam content: () => void = this.emptyContent;

  @Builder
  emptyContent() {
  }

  build() {
    Column() {
      this.content()
    }
    .width('100%')
    .borderRadius(16)
    .backgroundColor($r('app.color.bg_surface'))
    .border({ width: 0.5, color: $r('app.color.border_subtle') })
    .clip(true)
  }
}

@ComponentV2
export struct ListRow {
  @Param title: string = '';
  @Param subtitle: string = '';
  @Param value: string = '';
  @Param danger: boolean = false;
  @Param showChevron: boolean = true;
  @Param last: boolean = false;
  @Param onTap: () => void = () => {};

  build() {
    Column() {
      Row({ space: 12 }) {
        Column({ space: 2 }) {
          Text(this.title)
            .fontSize(15)
            .fontColor(this.danger ? $r('app.color.dot_danger') : $r('app.color.text_primary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          if (this.subtitle) {
            Text(this.subtitle)
              .fontSize(11)
              .fontColor($r('app.color.text_secondary'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        if (this.value) {
          Text(this.value)
            .fontSize(13)
            .fontColor($r('app.color.text_secondary'))
            .maxLines(1)
        }
        if (this.showChevron) {
          Chevron()
        }
      }
      .width('100%')
      .constraintSize({ minHeight: 52 })
      .padding({ left: 16, right: 14, top: 10, bottom: 10 })
      .onClick(() => this.onTap())

      if (!this.last) {
        Row()
          .width('100%')
          .height(0.5)
          .backgroundColor($r('app.color.divider'))
          .margin({ left: 16 })
      }
    }
    .width('100%')
  }
}

@ComponentV2
export struct ToggleRow {
  @Param title: string = '';
  @Param subtitle: string = '';
  @Param value: boolean = false;
  @Param last: boolean = false;
  @Param onChange: (value: boolean) => void = (_value: boolean) => {};

  build() {
    Column() {
      Row({ space: 12 }) {
        Column({ space: 2 }) {
          Text(this.title)
            .fontSize(15)
            .fontColor($r('app.color.text_primary'))
          if (this.subtitle) {
            Text(this.subtitle)
              .fontSize(11)
              .fontColor($r('app.color.text_secondary'))
          }
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Toggle({ type: ToggleType.Switch, isOn: this.value })
          .selectedColor($r('app.color.action_primary_bg'))
          .onChange((value: boolean) => this.onChange(value))
      }
      .width('100%')
      .constraintSize({ minHeight: 52 })
      .padding({ left: 16, right: 16, top: 8, bottom: 8 })

      if (!this.last) {
        Row()
          .width('100%')
          .height(0.5)
          .backgroundColor($r('app.color.divider'))
          .margin({ left: 16 })
      }
    }
    .width('100%')
  }
}

@ComponentV2
export struct PrimaryButton {
  @Param label: string = '';
  @Param danger: boolean = false;
  @Param isEnabled: boolean = true;
  @Param busy: boolean = false;
  @Param onTap: () => void = () => {};

  build() {
    Button() {
      Row({ space: 8 }) {
        if (this.busy) {
          LoadingProgress()
            .width(16)
            .height(16)
            .color($r('app.color.action_primary_fg'))
        }
        Text(this.label)
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.danger ? $r('app.color.on_danger_fg') : $r('app.color.action_primary_fg'))
      }
    }
    .width('100%')
    .height(46)
    .borderRadius(23)
    .backgroundColor(this.danger ? $r('app.color.dot_danger') : $r('app.color.action_primary_bg'))
    .opacity(this.isEnabled ? 1 : 0.4)
    .enabled(this.isEnabled && !this.busy)
    .onClick(() => this.onTap())
  }
}

@ComponentV2
export struct GhostButton {
  @Param label: string = '';
  @Param danger: boolean = false;
  @Param onTap: () => void = () => {};

  build() {
    Button(this.label)
      .layoutWeight(1)
      .height(42)
      .fontSize(14)
      .fontColor(this.danger ? $r('app.color.dot_danger') : $r('app.color.text_primary'))
      .backgroundColor($r('app.color.fill_subtle'))
      .borderRadius(21)
      .onClick(() => this.onTap())
  }
}

@ComponentV2
export struct SegmentedControl {
  @Param options: string[] = [];
  @Param selected: number = 0;
  @Param onSelect: (index: number) => void = (_index: number) => {};

  build() {
    Row() {
      ForEach(this.options, (label: string, index: number) => {
        Text(label)
          .fontSize(13)
          .fontWeight(this.selected === index ? FontWeight.Medium : FontWeight.Normal)
          .fontColor(this.selected === index ? $r('app.color.text_primary') : $r('app.color.text_secondary'))
          .textAlign(TextAlign.Center)
          .layoutWeight(1)
          .height(30)
          .borderRadius(15)
          .backgroundColor(this.selected === index ? $r('app.color.bg_surface') : Color.Transparent)
          .onClick(() => this.onSelect(index))
      }, (label: string, index: number) => `${index}_${label}`)
    }
    .width('100%')
    .height(34)
    .padding(2)
    .borderRadius(17)
    .backgroundColor($r('app.color.fill_subtle'))
  }
}

@ComponentV2
export struct RiskPill {
  @Param level: string = 'L1_LOW';
  @Param text: string = '';

  private label(): string {
    if (this.text) return this.text;
    if (this.level === 'L3_HIGH') return '高危';
    if (this.level === 'L2_MEDIUM') return '中风险';
    return '低风险';
  }

  private fg(): Resource {
    if (this.level === 'L3_HIGH') return $r('app.color.dot_danger');
    if (this.level === 'L2_MEDIUM') return $r('app.color.dot_warning');
    return $r('app.color.text_secondary');
  }

  private bg(): Resource {
    if (this.level === 'L3_HIGH') return $r('app.color.danger_soft');
    if (this.level === 'L2_MEDIUM') return $r('app.color.warning_soft');
    return $r('app.color.fill_subtle');
  }

  build() {
    Text(this.label())
      .fontSize(10)
      .fontWeight(FontWeight.Medium)
      .fontColor(this.fg())
      .backgroundColor(this.bg())
      .borderRadius(7)
      .padding({ left: 7, right: 7, top: 2, bottom: 2 })
  }
}

@ComponentV2
export struct EmptyHint {
  @Param title: string = '';
  @Param desc: string = '';

  build() {
    Column({ space: 6 }) {
      Text(this.title)
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text_secondary'))
      if (this.desc) {
        Text(this.desc)
          .fontSize(12)
          .fontColor($r('app.color.text_muted'))
          .textAlign(TextAlign.Center)
      }
    }
    .width('100%')
    .padding({ top: 34, bottom: 34, left: 20, right: 20 })
  }
}

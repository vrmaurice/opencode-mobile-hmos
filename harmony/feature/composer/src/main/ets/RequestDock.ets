// What the agent is waiting for, answered inside the composer's own glass: a permission, or a form's
// questions one page at a time. After `ios/OpenCode/Composer/RequestDockView.swift`.
import { Haptics, Metrics, t } from 'core';
import { FormField, FormInfo, FormOption, PermissionInfo } from 'server';

interface PatchFile {
  file?: string;
  patch?: string;
}

@ComponentV2
struct DockButton {
  @Require @Param label: string;
  @Param prominent: boolean = false;
  @Param destructive: boolean = false;
  @Param usable: boolean = true;
  @Event onTap: () => void = () => {
  };

  build() {
    Text(this.label)
      .fontSize(17)
      .fontWeight(FontWeight.Medium)
      .fontColor(this.prominent ? $r('app.color.send_glyph') :
        this.destructive ? $r('app.color.danger') : $r('app.color.text'))
      .textAlign(TextAlign.Center)
      .height(Metrics.control)
      .layoutWeight(1)
      .borderRadius(Metrics.control / 2)
      .backgroundColor(this.prominent ? $r('app.color.send_fill') : $r('app.color.quiet_fill'))
      .opacity(this.usable ? 1 : 0.4)
      .enabled(this.usable)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
      .onClick(() => {
        Haptics.tap();
        this.onTap();
      })
  }
}

@ComponentV2
export struct PermissionDock {
  @Require @Param request: PermissionInfo;
  @Param replying: boolean = false;
  @Param error: string = '';
  @Event onAnswer: (decision: string) => void = () => {
  };

  private get title(): string {
    const action = this.request.action;
    const known: Record<string, string> = {
      'shell': 'Run this command?', 'bash': 'Run this command?', 'edit': 'Edit this file?', 'write': 'Write this file?',
      'read': 'Read this file?', 'webfetch': 'Open this page?', 'external_directory': 'Use a folder outside the project?'
    };
    return known[action] !== undefined ? t(known[action]) : t('Allow {0}?', action.replace(/[_-]/g, ' '));
  }

  /** An edit's diff from its first hunk, when the request carries one. The card already names the file. */
  private get patch(): string[] {
    const files = this.request.metadata?.['files'] as PatchFile[] | undefined;
    const patch = Array.isArray(files) && files.length > 0 ? files[0].patch : undefined;
    if (typeof patch !== 'string') {
      return [];
    }
    const lines = patch.split('\n');
    const first = Math.max(0, lines.findIndex((line) => line.startsWith('@@')));
    return lines.slice(first, first + 60);
  }

  build() {
    Column({ space: 12 }) {
      Text(this.title).fontSize(17).fontWeight(FontWeight.Bold).fontColor($r('app.color.text'))
      Scroll() {
        Column({ space: 6 }) {
          ForEach(this.request.resources.slice(0, 12), (resource: string) => {
            Text(resource)
              .fontFamily('monospace')
              .fontSize(14)
              .lineHeight(20)
              .fontColor($r('app.color.body_text'))
              .width('100%')
          }, (resource: string, index: number) => `${index} ${resource}`)
          if (this.request.resources.length > 12) {
            Text(t('and {0} more', this.request.resources.length - 12)).fontSize(13).fontColor($r('app.color.text_weak'))
          }
          ForEach(this.patch, (line: string) => {
            Text(line === '' ? ' ' : line)
              .fontFamily('monospace')
              .fontSize(13)
              .lineHeight(18)
              .width('100%')
              .wordBreak(WordBreak.BREAK_ALL)
              .fontColor(line.startsWith('+') ? $r('app.color.diff_added') :
                line.startsWith('-') ? $r('app.color.diff_removed') : $r('app.color.text_weak'))
              .backgroundColor(line.startsWith('+') ? $r('app.color.diff_added_fill') :
                line.startsWith('-') ? $r('app.color.diff_removed_fill') : Color.Transparent)
          }, (line: string, index: number) => `${index} ${line}`)
        }
        .alignItems(HorizontalAlign.Start)
      }
      .constraintSize({ maxHeight: 200 })
      .align(Alignment.TopStart)
      .scrollBar(BarState.Auto)

      if (this.error !== '') {
        Text(t(this.error)).fontSize(13).fontColor($r('app.color.danger'))
      }
      Row({ space: 8 }) {
        DockButton({ label: t('Deny'), destructive: true, usable: !this.replying, onTap: () => this.onAnswer('reject') })
        if ((this.request.save ?? []).length > 0) {
          DockButton({ label: t('Always'), usable: !this.replying, onTap: () => this.onAnswer('always') })
        }
        DockButton({
          label: t('Allow Once'),
          prominent: true,
          usable: !this.replying,
          onTap: () => this.onAnswer('once')
        })
      }
      .width('100%')
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .padding({ left: 20, right: 20, top: 18, bottom: 14 })
  }
}

@ComponentV2
export struct FormDock {
  @Require @Param form: FormInfo;
  @Param replying: boolean = false;
  @Param error: string = '';
  @Event onAnswer: (answer: Record<string, Object>) => void = () => {
  };
  @Event onDismiss: () => void = () => {
  };
  @Local page: number = 0;
  /** Chosen values by field; several for a multiple choice. */
  @Local chosen: Map<string, string[]> = new Map<string, string[]>();
  @Local words: Map<string, string> = new Map<string, string>();

  private get field(): FormField {
    return this.form.fields[Math.min(this.page, this.form.fields.length - 1)];
  }

  private get isLast(): boolean {
    return this.page >= this.form.fields.length - 1;
  }

  private isMultiple(field: FormField): boolean {
    return field.type === 'multiselect' || field.type === 'strings' || field.type === 'array';
  }

  private value(field: FormField): Object | undefined {
    const typed = (this.words.get(field.key) ?? '').trim();
    const picked = this.chosen.get(field.key) ?? [];
    if (field.type === 'boolean') {
      return picked.length > 0 ? picked[0] === 'true' : undefined;
    }
    if (this.isMultiple(field)) {
      const all = typed === '' ? picked : picked.concat([typed]);
      return all.length > 0 ? all : undefined;
    }
    const single = typed !== '' ? typed : picked[0];
    if (single !== undefined && (field.type === 'number' || field.type === 'integer')) {
      return isNaN(Number(single)) ? undefined : Number(single);
    }
    return single;
  }

  private options(field: FormField): FormOption[] {
    return field.type === 'boolean' ? [{ value: 'true', label: t('Yes') }, { value: 'false', label: t('No') }] :
      field.options ?? [];
  }

  private choose(field: FormField, value: string): void {
    const picked = this.chosen.get(field.key) ?? [];
    if (this.isMultiple(field)) {
      this.chosen.set(field.key, picked.includes(value) ? picked.filter((other) => other !== value) :
        picked.concat([value]));
    } else {
      this.chosen.set(field.key, [value]);
      this.words.set(field.key, '');
    }
  }

  private next(): void {
    if (!this.isLast) {
      this.page += 1;
      return;
    }
    const answer: Record<string, Object> = {};
    this.form.fields.forEach((field) => {
      const value = this.value(field);
      if (value !== undefined) {
        answer[field.key] = value;
      }
    });
    this.onAnswer(answer);
  }

  build() {
    Column({ space: 12 }) {
      Row({ space: 8 }) {
        Text(this.field.title ?? this.form.title ?? t('Question'))
          .fontSize(17)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text'))
          .layoutWeight(1)
        if (this.form.fields.length > 1) {
          Text(t('{0} of {1}', this.page + 1, this.form.fields.length)).fontSize(13).fontColor($r('app.color.text_weak'))
        }
      }
      .width('100%')

      if (this.field.description) {
        Text(this.field.description).fontSize(15).lineHeight(21).fontColor($r('app.color.body_text')).width('100%')
      }
      Scroll() {
        Column({ space: 4 }) {
          ForEach(this.options(this.field), (option: FormOption) => {
            Row({ space: 12 }) {
              SymbolGlyph((this.chosen.get(this.field.key) ?? []).includes(option.value) ?
              $r('sys.symbol.checkmark_circle_fill') : $r('sys.symbol.circle'))
                .fontSize(22)
                .fontColor([(this.chosen.get(this.field.key) ?? []).includes(option.value) ?
                $r('app.color.accent') : $r('app.color.text_tertiary')])
              Column({ space: 2 }) {
                Text(option.label ?? option.value).fontSize(17).fontColor($r('app.color.text'))
                if (option.description) {
                  Text(option.description).fontSize(13).fontColor($r('app.color.text_weak'))
                }
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
            }
            .width('100%')
            .constraintSize({ minHeight: Metrics.control })
            .onClick(() => this.choose(this.field, option.value))
          }, (option: FormOption) => `${this.page} ${option.value}`)
          if (this.field.type !== 'boolean' && (this.field.custom === true || this.options(this.field).length === 0)) {
            TextInput({
              text: this.words.get(this.field.key) ?? '',
              placeholder: this.options(this.field).length === 0 ? t('Your answer') : t('Or type your own answer')
            })
              .fontSize(17)
              .height(Metrics.control)
              .borderRadius(10)
              .backgroundColor($r('app.color.quiet_fill'))
              .onChange((text: string) => {
                this.words.set(this.field.key, text);
              })
          }
        }
      }
      .constraintSize({ maxHeight: 260 })
      .align(Alignment.TopStart)

      if (this.error !== '') {
        Text(t(this.error)).fontSize(13).fontColor($r('app.color.danger'))
      }
      Row({ space: 8 }) {
        DockButton({
          label: this.page === 0 ? t('Dismiss') : t('Back'),
          usable: !this.replying,
          onTap: () => {
            if (this.page === 0) {
              this.onDismiss();
            } else {
              this.page -= 1;
            }
          }
        })
        DockButton({
          label: this.isLast ? t('Send') : t('Next'),
          prominent: true,
          usable: !this.replying && (this.field.required !== true || this.value(this.field) !== undefined),
          onTap: () => this.next()
        })
      }
      .width('100%')
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .padding({ left: 20, right: 20, top: 18, bottom: 14 })
  }
}

/**
 * 尼康云创登录视图。
 *
 * 登录方式由页面标题栏的玻璃分段控件控制（0 账号密码 / 1 短信验证码 /
 * 2 离线演示），本组件只负责表单、倒计时与演示入口；网络、cookie、token
 * 全部交给 NikonCloudService。
 */
import { NikonCloudService } from '../services/NikonCloudService';
import { NikonCredentialStore, NikonSavedCredential } from '../services/NikonCredentialStore';
import { WindowUtils } from '../utils/WindowUtils';
import {
  ControlHeight,
  FontSize,
  LineHeight,
  Radius,
  RowHeight,
  pillRadius
} from '../utils/UiTokens';
import { ThemeColor } from '../utils/ThemeColor';

@ComponentV2
export struct NikonCloudLoginView {
  @Param svc: NikonCloudService = NikonCloudService.getInstance();
  /** 0 账号密码、1 短信验证码、2 离线演示。 */
  @Param modeIndex: number = 0;
  /** 内容需要避让的顶部高度（标题栏 + 分段控件）。 */
  @Param topInset: number = 0;
  @Local username: string = '';
  @Local password: string = '';
  @Local phone: string = '';
  @Local code: string = '';
  @Local countdown: number = 0;
  /** 用户显式勾选后才保存密码；默认关闭。 */
  @Local savePassword: boolean = false;
  private timerId: number = -1;
  private readonly credentials: NikonCredentialStore = NikonCredentialStore.getInstance();
  private credentialLoaded: boolean = false;

  aboutToAppear(): void {
    this.loadSavedCredential();
  }

  aboutToDisappear(): void {
    this.stopCountdown();
  }

  private async loadSavedCredential(): Promise<void> {
    if (this.credentialLoaded) return;
    const saved: NikonSavedCredential | null = await this.credentials.load();
    this.credentialLoaded = true;
    if (saved === null) return;
    // 用户已经开始输入时不要覆盖；正常进入页面时字段应为空。
    if (this.username !== '' || this.password !== '') return;
    this.username = saved.username;
    this.password = saved.password;
    this.savePassword = true;
  }

  private onSavePasswordChanged(isOn: boolean): void {
    this.savePassword = isOn;
    if (!isOn) {
      this.credentials.clear();
    }
  }

  @Monitor('modeIndex')
  onModeChanged(): void {
    this.stopCountdown();
    this.countdown = 0;
    this.svc.loginError = '';
  }

  private toast(message: ResourceStr): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: message, duration: 2500 });
    } catch (_e) {
      // ignore
    }
  }

  private stopCountdown(): void {
    if (this.timerId !== -1) {
      clearInterval(this.timerId);
      this.timerId = -1;
    }
  }

  private startCountdown(): void {
    this.stopCountdown();
    this.countdown = 60;
    this.timerId = setInterval(() => {
      if (this.countdown <= 1) {
        this.countdown = 0;
        this.stopCountdown();
        return;
      }
      this.countdown -= 1;
    }, 1000);
  }

  private async onSendCode(): Promise<void> {
    if (this.countdown > 0 || this.svc.authBusy) return;
    const ok = await this.svc.sendSmsCode(this.phone.trim());
    if (ok) {
      this.startCountdown();
      this.toast($r('app.string.nikon_cloud_code_sent'));
    }
  }

  private async onLogin(): Promise<void> {
    if (this.svc.authBusy) return;
    if (this.modeIndex === 1) {
      await this.svc.loginWithSms(this.phone.trim(), this.code.trim());
      return;
    }
    await this.svc.loginWithPassword(this.username.trim(), this.password);
    if (this.svc.state !== 'ready') return;
    if (this.savePassword) {
      const saved = await this.credentials.save(this.username.trim(), this.password);
      if (saved) {
        this.toast($r('app.string.nikon_cloud_password_saved'));
      } else {
        this.toast($r('app.string.nikon_cloud_password_save_failed'));
      }
    } else {
      await this.credentials.clear();
    }
  }

  private async onEnterDemo(): Promise<void> {
    if (this.svc.authBusy) return;
    await this.svc.enterDemo();
  }

  private bottomPadding(): number {
    const px = WindowUtils.navigationIndicatorHeightPx;
    return 24 + (px > 0 ? px2vp(px) : 0);
  }

  @Builder
  HeroBanner() {
    Stack({ alignContent: Alignment.BottomStart }) {
      Column({ space: 4 }) {
        Text('NIKON')
          .fontSize(FontSize.Micro)
          .lineHeight(LineHeight.Micro)
          .fontWeight(FontWeight.Medium)
          .fontColor('#E8B84A')
          .letterSpacing(2)
        Text('Imaging Cloud')
          .fontSize(FontSize.Title)
          .lineHeight(LineHeight.Title)
          .fontWeight(FontWeight.Bold)
          .fontColor(Color.White)
      }
      .alignItems(HorizontalAlign.Start)
      .padding({ left: 18, right: 18, bottom: 20 })
    }
    .width('100%')
    .height(140)
    .borderRadius(Radius.Card)
    .clip(true)
    .linearGradient({
      angle: 120,
      colors: [
        ['#0B1B26', 0.0],
        ['#143647', 0.62],
        ['#2C5A66', 1.0]
      ]
    })
  }

  @Builder
  SavePasswordRow() {
    Row({ space: 10 }) {
      Toggle({ type: ToggleType.Checkbox, isOn: this.savePassword })
        .selectedColor(ThemeColor.fill())
        .enabled(!this.svc.authBusy)
        .onChange((isOn: boolean) => { this.onSavePasswordChanged(isOn); })

      Column({ space: 2 }) {
        Text($r('app.string.nikon_cloud_save_password'))
          .fontSize(FontSize.Body)
          .lineHeight(LineHeight.Body)
          .fontColor($r('app.color.text_primary'))
          .width('100%')
        Text($r('app.string.nikon_cloud_save_password_hint'))
          .fontSize(FontSize.Caption)
          .lineHeight(LineHeight.Caption)
          .fontColor($r('app.color.text_tertiary'))
          .width('100%')
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  LoginForm() {
    Column({ space: 14 }) {
      Column({ space: 4 }) {
        Text($r('app.string.nikon_cloud_login_title'))
          .fontSize(FontSize.CardTitle)
          .fontWeight(FontWeight.Medium)
          .lineHeight(LineHeight.CardTitle)
          .fontColor($r('app.color.text_primary'))
          .width('100%')
        Text($r('app.string.nikon_cloud_login_subtitle'))
          .fontSize(FontSize.Section)
          .fontColor($r('app.color.text_secondary'))
          .lineHeight(LineHeight.Section)
          .width('100%')
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)

      Column() {
        if (this.modeIndex === 0) {
          Row({ space: 10 }) {
            SymbolGlyph($r('sys.symbol.person'))
              .fontSize(20)
              .fontColor([$r('app.color.text_tertiary')])
            TextInput({ placeholder: $r('app.string.nikon_cloud_account_hint'), text: this.username })
              .layoutWeight(1)
              .height(RowHeight.Single)
              .fontSize(FontSize.Body)
              .fontColor($r('app.color.text_primary'))
              .placeholderColor($r('app.color.text_tertiary'))
              .backgroundColor(Color.Transparent)
              .padding({ left: 0, right: 0 })
              .onChange((value: string) => { this.username = value; })
          }
          .width('100%')
          .padding({ left: 12, right: 12 })
          .alignItems(VerticalAlign.Center)

          Divider()
            .color($r('app.color.divider'))
            .margin({ left: 42, right: 12 })

          Row({ space: 10 }) {
            SymbolGlyph($r('sys.symbol.lock'))
              .fontSize(20)
              .fontColor([$r('app.color.text_tertiary')])
            TextInput({ placeholder: $r('app.string.nikon_cloud_password_hint'), text: this.password })
              .type(InputType.Password)
              .showPasswordIcon(true)
              .layoutWeight(1)
              .height(RowHeight.Single)
              .fontSize(FontSize.Body)
              .fontColor($r('app.color.text_primary'))
              .placeholderColor($r('app.color.text_tertiary'))
              .backgroundColor(Color.Transparent)
              .padding({ left: 0, right: 0 })
              .onChange((value: string) => { this.password = value; })
          }
          .width('100%')
          .padding({ left: 12, right: 12 })
          .alignItems(VerticalAlign.Center)
        } else {
          Row({ space: 10 }) {
            SymbolGlyph($r('sys.symbol.phone'))
              .fontSize(20)
              .fontColor([$r('app.color.text_tertiary')])
            TextInput({ placeholder: $r('app.string.nikon_cloud_phone_hint'), text: this.phone })
              .type(InputType.PhoneNumber)
              .maxLength(11)
              .layoutWeight(1)
              .height(RowHeight.Single)
              .fontSize(FontSize.Body)
              .fontColor($r('app.color.text_primary'))
              .placeholderColor($r('app.color.text_tertiary'))
              .backgroundColor(Color.Transparent)
              .padding({ left: 0, right: 0 })
              .onChange((value: string) => { this.phone = value; })
          }
          .width('100%')
          .padding({ left: 12, right: 12 })
          .alignItems(VerticalAlign.Center)

          Divider()
            .color($r('app.color.divider'))
            .margin({ left: 42, right: 12 })

          Row({ space: 10 }) {
            SymbolGlyph($r('sys.symbol.message'))
              .fontSize(20)
              .fontColor([$r('app.color.text_tertiary')])
            TextInput({ placeholder: $r('app.string.nikon_cloud_code_hint'), text: this.code })
              .type(InputType.Number)
              .maxLength(6)
              .layoutWeight(1)
              .height(RowHeight.Single)
              .fontSize(FontSize.Body)
              .fontColor($r('app.color.text_primary'))
              .placeholderColor($r('app.color.text_tertiary'))
              .backgroundColor(Color.Transparent)
              .padding({ left: 0, right: 0 })
              .onChange((value: string) => { this.code = value; })

            Button(this.countdown > 0
              ? $r('app.string.nikon_cloud_resend_code', this.countdown)
              : $r('app.string.nikon_cloud_send_code'))
              .width(110)
              .height(32)
              .fontSize(FontSize.Caption)
              .fontColor(ThemeColor.text())
              .backgroundColor(ThemeColor.soft())
              .borderRadius(pillRadius(32))
              .enabled(this.countdown === 0 && !this.svc.authBusy)
              .onClick(() => { this.onSendCode(); })
          }
          .width('100%')
          .padding({ left: 12, right: 12 })
          .alignItems(VerticalAlign.Center)
        }
      }
      .width('100%')
      .backgroundColor($r('app.color.bg_page'))
      .borderRadius(Radius.Inner)
      .clip(true)

      if (this.modeIndex === 0) {
        this.SavePasswordRow()
      }

      if (this.svc.loginError !== '') {
        Text(this.svc.loginError)
          .fontSize(FontSize.Section)
          .fontColor($r('app.color.status_error'))
          .lineHeight(LineHeight.Section)
          .width('100%')
      }

      Button() {
        Row({ space: 8 }) {
          if (this.svc.authBusy) {
            LoadingProgress()
              .width(18).height(18)
              .color(ThemeColor.onFill())
          }
          Text(this.svc.authBusy
            ? $r('app.string.nikon_cloud_logging_in')
            : $r('app.string.nikon_cloud_login_button'))
            .fontSize(FontSize.CardTitle)
            .fontWeight(FontWeight.Medium)
            .lineHeight(LineHeight.CardTitle)
            .fontColor(ThemeColor.onFill())
        }
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .height(ControlHeight.Bar)
      .backgroundColor(ThemeColor.fill())
      .linearGradient(ThemeColor.metalGradient())
      .border(ThemeColor.metalBorder())
      .clip(true)
      .borderRadius(pillRadius(ControlHeight.Bar))
      .enabled(!this.svc.authBusy)
      .onClick(() => { this.onLogin(); })
    }
    .width('100%')
    .padding(16)
    .backgroundColor($r('app.color.bg_surface'))
    .borderRadius(Radius.Card)
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  DemoCard() {
    Column({ space: 12 }) {
      Text($r('app.string.nikon_cloud_mock_title'))
        .fontSize(FontSize.CardTitle)
        .fontWeight(FontWeight.Medium)
        .lineHeight(LineHeight.CardTitle)
        .fontColor($r('app.color.text_primary'))
        .width('100%')

      Text($r('app.string.nikon_cloud_mock_desc'))
        .fontSize(FontSize.Body)
        .fontColor($r('app.color.text_secondary'))
        .lineHeight(LineHeight.Reading)
        .width('100%')

      Button() {
        Row({ space: 8 }) {
          if (this.svc.authBusy) {
            LoadingProgress()
              .width(18).height(18)
              .color(ThemeColor.onFill())
          }
          Text($r('app.string.nikon_cloud_enter_demo'))
            .fontSize(FontSize.CardTitle)
            .fontWeight(FontWeight.Medium)
            .lineHeight(LineHeight.CardTitle)
            .fontColor(ThemeColor.onFill())
        }
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .height(ControlHeight.Bar)
      .backgroundColor(ThemeColor.fill())
      .linearGradient(ThemeColor.metalGradient())
      .border(ThemeColor.metalBorder())
      .clip(true)
      .borderRadius(pillRadius(ControlHeight.Bar))
      .enabled(!this.svc.authBusy)
      .onClick(() => { this.onEnterDemo(); })
    }
    .width('100%')
    .padding(16)
    .backgroundColor($r('app.color.bg_surface'))
    .borderRadius(Radius.Card)
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    Scroll() {
      Column({ space: 16 }) {
        this.HeroBanner()
        if (this.modeIndex === 2) {
          this.DemoCard()
        } else {
          this.LoginForm()
        }
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 8, bottom: this.bottomPadding() })
    }
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off)
    .align(Alignment.Top)
    .contentStartOffset(this.topInset)
  }
}

/**
 * 尼康云创（Nikon Imaging Cloud）数据模型。
 *
 * 这里只放 UI 与 service 共用的结构；API 原始响应在 NikonCloudService 内部
 * 用可选字段接口接收，避免界面层依赖服务端的 snake_case 字段。
 */

/** 登录后的账号信息。 */
export interface NikonCloudUser {
  guid: string;
  displayName: string;
  email: string;
  countryCode: string;
  languageCode: string;
  /** 手机号登录时服务端可能不回 email，用手机号补一个展示名。 */
  phone: string;
  /** true 表示这是内置示例账号，不连接尼康服务器。 */
  demo: boolean;
}

/** 色彩方案卡片/详情共用的展示模型。 */
export interface NikonRecipe {
  id: string;
  name: string;
  /** 创作者展示名，例如 Nikon、创作者昵称或「我」。 */
  creator: string;
  /** 'nikon' | 'mine' | 'other'，只用于角标。 */
  creatorKind: string;
  imageUrl: string;
  description: string;
  /** 服务端的 public_date / registration_date / modifyDate，已格式化。 */
  dateText: string;
  /** 0 未知，2 Nikon 公共方案，3 已注册相机，4 已保存，5 其他。 */
  dataStatus: number;
  /** 已保存副本指向的公开方案 ID；公开方案本身为空。 */
  resourceId?: string;
  /** 服务端 createdBy：0 云创、1 NIS、2 公开方案。 */
  createdBy?: number;
  pictureControlName: string;
  /** 用于图片加载失败时的渐变占位色。 */
  colors: string[];
  /** 详情页展示的色彩参数，已转成「名称：值」。 */
  params: string[];
  shootingInfo: string;
}

/** 「已保存」里的方案册。 */
export interface NikonRecipeBook {
  id: string;
  name: string;
  /** 1 表示公开，0 表示私有。 */
  publicSetting: number;
  count: number;
}

/** 一台相机；同时承载色彩方案槽位与首页相机信息。 */
export interface NikonCamera {
  deviceId: string;
  name: string;
  serialNo: string;
  imageUrl: string;
  /** '0' 未连接，'1' 已连接；其它值按未知处理。 */
  connectionState: string;
  firmwareVersion: string;
  firmwareLatest: string;
  /** 相机首页里的购买/注册信息，可空。 */
  purchaseDate: string;
  registrationDate: string;
  lastConnection: string;
  recipeIds: string[];
  /** 0 未发送，1 等待同步，2 已同步。 */
  syncStatus: number;
  syncDate: string;
}

/** 相机上的一个色彩方案槽位（9 个，按相机显示顺序）。 */
export interface NikonCameraSlot {
  index: number;
  recipe: NikonRecipe | null;
}

/** 登录方式。 */
export type NikonLoginMode = 'password' | 'sms';

/** 服务状态。 */
export type NikonCloudState = 'loggedOut' | 'loading' | 'ready';

/** 原始 token 响应。 */
export interface NikonTokenRaw {
  access_token?: string;
  refresh_token?: string;
  expires_in?: number;
  token_type?: string;
  id_token?: string;
  error?: string;
  error_description?: string;
}

/** userinfo 响应。 */
export interface NikonUserInfoRaw {
  guid?: string;
  sub?: string;
  name?: string;
  preferred_username?: string;
  email?: string;
  phone?: string;
  countryCode?: string;
  languageCode?: string;
}

/** 图片字段。 */
export interface NikonImageRaw {
  url?: string;
  alt?: string;
}

/** /bff/recipe、/bff/recipe/published、/bff/recipe/camera 里的方案。 */
export interface NikonRecipeRaw {
  id?: string;
  name?: string;
  creator?: string | number;
  /** 灵感库/已保存返回 {url}，相机页返回的是 URL 字符串，两种都兼容。 */
  img?: NikonImageRaw | string;
  image?: NikonImageRaw;
  description?: string;
  caption?: string;
  comment?: string;
  public_date?: string;
  registration_date?: string;
  creation_date?: string;
  modifying_date?: string;
  modifyDate?: string;
  data_status?: number;
  dataStatus?: number;
  resource_id?: string;
  resourceId?: string;
  created_by?: number;
  createdBy?: number;
  picture_controll_name?: string;
  pictureControlName?: string;
  picture_controll_based?: string;
  picture_controll_setting?: NikonRecipeParamRaw[];
  picture_controll_color_setting?: NikonRecipeParamRaw[];
  shooting_information?: NikonShootingInfoRaw;
  tag?: string;
  tags?: string[];
}

export interface NikonRecipeParamRaw {
  id?: string;
  name?: string;
  param?: string | number;
  phys?: string;
}

export interface NikonShootingInfoRaw {
  time?: string;
  location?: string;
  lens?: string;
  focal_length?: string;
  shutter_speed?: string;
  aperture?: string;
  iso?: string;
}

export interface NikonBookRaw {
  id?: string;
  name?: string;
  label?: string;
  public_setting?: number;
  publicSetting?: number;
  publish?: boolean;
  count?: number;
}

export interface NikonCameraRaw {
  deviceId?: string;
  device_id?: string;
  name?: string;
  serial_no?: string;
  serialNo?: string;
  url?: string;
  image?: NikonImageRaw;
  recipeIds?: string[];
  recipe_ids?: string[];
  connection_state?: string;
  firmware?: NikonFirmwareRaw;
  purchase_date?: string;
  registration_date?: string;
  last_connection_time?: string;
  recipe?: boolean;
  num?: number;
  id?: number;
  pn?: string;
}

export interface NikonFirmwareRaw {
  version?: string;
  version_latest?: string;
}

export interface NikonSyncRaw {
  deviceId?: string;
  status?: number;
  date?: string;
}

export interface NikonRecipeIndexRaw {
  error_code?: string;
  authority?: number;
  isNew?: boolean;
  nis?: string;
  localRecipes?: NikonRecipeRaw[];
  books?: NikonBookRaw[];
  cameras?: NikonCameraRaw[];
}

export interface NikonPublishedRaw {
  error_code?: string;
  authority?: number;
  isNew?: boolean;
  recipes?: NikonRecipeRaw[];
  books?: NikonBookRaw[];
  short_url?: string;
}

export interface NikonCameraPageRaw {
  error_code?: string;
  authority?: number;
  isNew?: boolean;
  camera?: NikonCameraRaw[];
  recipe?: NikonRecipeRaw[];
  sync?: NikonSyncRaw[];
}

export interface NikonHomeRaw {
  error_code?: string;
  registered_nic?: boolean;
  camera?: NikonCameraRaw[];
  accessCode?: string;
  userRegistrationDate?: string;
}

import '../../config/util.dart';
import '../../store/user.dart';
import '../request/request.dart';

/// 登录函数
Future<ResponseOptions<dynamic>> loginByPassword({ required String password, required String username }) async {
  final dateNow = DateTime.now().millisecondsSinceEpoch ~/ 1000;
  
  // 加密密码
  final encryptResult = cryptoAesEncrypt({
    'pwd': password,
    'code': '',
    'clienttime_ms': dateNow.toString(),
  });
  
  // 构建请求数据
  final dataMap = <String, dynamic>{
    'plat': 1,
    'support_multi': 1,
    'clienttime_ms': dateNow,
    't1': '562a6f12a6e803453647d16a08f5f0c2ff7eee692cba2ab74cc4c8ab47fc467561a7c6b586ce7dc46a63613b246737c03a1dc8f8d162d8ce1d2c71893d19f1d4b797685a4c6d3d81341cbde65e488c4829a9b4d42ef2df470eb102979fa5adcdd9b4eecfea8b909ff7599abeb49867640f10c3c70fc444effca9d15db44a9a6c907731e2bb0f22cd9b3536380169995693e5f0e2424e3378097d3813186e3fe96bbe7023808a0981b4e2b6135a76faac',
    't2': '31c4daf4cf480169ccea1cb7d4a209295865a9d2b788510301694db229b87807469ea0d41b4d4b9173c2151da7294aeebfc9738df154bbdf11a4e117bb5dff6a3af8ce5ce333e681c1f29a44038f27567d58992eb81283e080778ac77db1400fdf49b7cf7e26be2e5af4da7830cc3be4',
    't3': 'MCwwLDAsMCwwLDAsMCwwLDA=',
    'username': username,
    'params': encryptResult['str'],
    'pk': cryptoRSAEncrypt({
      'clienttime_ms': dateNow,
      'key': encryptResult['key'],
    }).toUpperCase(),
  };
  
  try {
    // 发送请求
    final response = await createRequest(RequestOptions(
      params: {},
      url: '/v9/login_by_pwd',
      method: 'POST',
      data: dataMap,
      encryptType: 'android',
      // cookie: params['cookie'] ?? <String, dynamic>{},
      cookie: <String, dynamic>{},
      headers: {'x-router': 'login.user.kugou.com'},
    ));
    
    final body = response.body as Map<String, dynamic>? ?? {};
    
    if (body['status'] == 1) {
      final secuParams = body['data']?['secu_params'] as String?;
      if (secuParams != null && secuParams.isNotEmpty) {
        final getToken = cryptoAesDecrypt(secuParams, (encryptResult['key'] ?? ''));
        
        if (getToken is Map<String, dynamic>) {
          // 合并数据
          body['data'] = {
            ...body['data'] ?? {},
            ...getToken,
          };
          
          // 添加到cookie
          final cookies = response.cookie;
          for (final entry in getToken.entries) {
            cookies.add('${entry.key}=${entry.value}');
          }
          response.cookie = cookies;
        } else if (getToken is String) {
          body['data']?['token'] = getToken;
          final cookies = response.cookie;
          cookies.add('token=$getToken');
          response.cookie = cookies;
        }
        
        // 添加其他cookie
        final cookies = response.cookie;
        final userid = body['data']?['userid'] ?? 0;
        final vipType = body['data']?['vip_type'] ?? 0;
        final vipToken = body['data']?['vip_token'] ?? '';
        
        cookies.add('userid=$userid');
        cookies.add('vip_type=$vipType');
        cookies.add('vip_token=$vipToken');
        response.cookie = cookies;
      }
      
      response.body = body;
    }
    
    return response;
  } catch (e) {
    rethrow;
  }
}

// —— 手机验证码登录（对应参考实现 captcha_sent / login_cellphone）——
const _liteT1Key = '5e4ef500e9597fe004bd09a46d8add98';
const _liteT1Iv = '04bd09a46d8add98';
const _liteT2Key = 'fd14b35e3f81af3817a20ae7adae7020';
const _liteT2Iv = '17a20ae7adae7020';
const _t3Fixed = 'MCwwLDAsMCwwLDAsMCwwLDA=';
const _deviceMac = '02:00:00:00:00:00';

/// 设备标识：与参考实现的 KUGOU_API_GUID / KUGOU_API_DEV 对应
final String _deviceGuid = cryptoMd5(getGuid());
final String _deviceDev = randomString(10).toUpperCase();

/// 手机号脱敏：保留前 2 位与末位，中间固定 5 个 * 占位（如 13*****0，与服务端参考实现一致）
String _maskMobile(String mobile) {
  if (mobile.isEmpty) return '';
  final first2 = mobile.substring(0, mobile.length >= 2 ? 2 : mobile.length);
  final last = mobile.length > 10 ? mobile.substring(10, 11) : '';
  return '$first2*****$last';
}

/// 发送手机验证码（`/v7/send_mobile_code`）
Future<ResponseOptions<dynamic>> sendMobileCaptcha({
  required String mobile,
}) async {
  final dataMap = <String, dynamic>{
    'businessid': 5,
    'mobile': mobile,
    'plat': 3,
  };

  // 走 HTTPS 网关并按 x-router 转发，避免明文 HTTP（iOS ATS 会拦截）
  return createRequest<dynamic>(RequestOptions(
    url: '/v7/send_mobile_code',
    method: 'POST',
    data: dataMap,
    encryptType: 'android',
    headers: {'x-router': 'login.user.kugou.com'},
    cookie: <String, dynamic>{},
    allowAnyStatus: true,
  ));
}

/// 手机验证码登录（`/v7/login_by_verifycode`）
///
/// 同一手机号绑定多个账号时，服务端返回的 `data.info_list` 会携带候选账号，
/// 需带 `userid` 再次调用以完成登录。
Future<ResponseOptions<dynamic>> loginByCellphone({
  required String mobile,
  required String code,
  String? userid,
}) async {
  final dateTime = DateTime.now().millisecondsSinceEpoch;

  // 加密手机号与验证码
  final encryptResult = cryptoAesEncrypt({
    'mobile': mobile,
    'code': code,
  });

  final dfid = userInstance.dfid.isNotEmpty
      ? userInstance.dfid
      : randomString(24);

  final t2 = cryptoAesEncrypt(
    '$_deviceGuid|0f607264fc6318a92b9e13c65db7cd3c|$_deviceMac|$_deviceDev|$dateTime',
    key: _liteT2Key,
    iv: _liteT2Iv,
  );
  final t1 = cryptoAesEncrypt(
    '|$dateTime',
    key: _liteT1Key,
    iv: _liteT1Iv,
  );

  final dataMap = <String, dynamic>{
    'plat': 1,
    'support_multi': 1,
    't1': isLite ? t1 : 0,
    't2': isLite ? t2 : 0,
    'clienttime_ms': dateTime,
    'mobile': _maskMobile(mobile),
    'key': signParamsKey(dateTime.toString()),
    'pk': cryptoRSAEncrypt({
      'clienttime_ms': dateTime,
      'key': encryptResult['key'],
    }).toUpperCase(),
    'params': encryptResult['str'],
  };

  if (userid != null && userid.isNotEmpty) {
    dataMap['userid'] = userid;
  }

  if (isLite) {
    dataMap['dfid'] = dfid;
    dataMap['dev'] = _deviceDev;
    dataMap['gitversion'] = '5f0b7c4';
  } else {
    dataMap['t3'] = _t3Fixed;
  }

  final response = await createRequest<dynamic>(RequestOptions(
    baseURL: 'https://loginserviceretry.kugou.com',
    url: '/v7/login_by_verifycode',
    method: 'POST',
    data: dataMap,
    encryptType: 'android',
    headers: {
      'support-calm': '1',
      'User-Agent': 'Android16-1070-11440-130-0-LOGIN-wifi',
    },
    cookie: <String, dynamic>{},
    allowAnyStatus: true,
  ));

  final body = response.body is Map<String, dynamic>
      ? response.body as Map<String, dynamic>
      : null;

  if (body != null && body['status'] == 1) {
    final rawData = body['data'];
    final data = rawData is Map
        ? Map<String, dynamic>.from(rawData)
        : <String, dynamic>{};
    final cookies = List<String>.from(response.cookie);

    final secuParams = data['secu_params'];
    if (secuParams is String && secuParams.isNotEmpty) {
      final getToken = cryptoAesDecrypt(secuParams, encryptResult['key']);
      if (getToken is Map) {
        final tokenMap = Map<String, dynamic>.from(getToken);
        data.addAll(tokenMap);
        for (final entry in tokenMap.entries) {
          cookies.add('${entry.key}=${entry.value}');
        }
      } else {
        data['token'] = getToken;
      }
    }

    body['data'] = data;
    response.body = body;

    void addCookie(String key, Object? value) {
      if (value == null) return;
      final text = value.toString();
      if (text.isNotEmpty && text != '0') cookies.add('$key=$text');
    }

    addCookie('t1', data['t1']);
    addCookie('token', data['token']);
    addCookie('userid', data['userid']);
    addCookie('vip_type', data['vip_type']);
    addCookie('vip_token', data['vip_token']);
    response.cookie = cookies;
  }

  return response;
}

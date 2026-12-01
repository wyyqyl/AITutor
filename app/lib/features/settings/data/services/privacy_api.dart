import 'dart:typed_data';

import 'package:dio/dio.dart' hide Headers;
import 'package:retrofit/retrofit.dart';

import '../models/privacy_dto.dart';

part 'privacy_api.g.dart';

@RestApi()
abstract class PrivacyApi {
  factory PrivacyApi(Dio dio) = _PrivacyApi;

  @GET('children/{child}/privacy')
  Future<RetentionPreferences> preferences(@Path() String child);

  @PUT('children/{child}/privacy')
  Future<RetentionPreferences> saveRetention(
    @Path() String child,
    @Body() RetentionPreferences value,
  );

  @GET('children/{child}/privacy/export')
  Future<ChildExport> records(@Path() String child);

  @GET('children/{child}/privacy/files/{file}')
  @DioResponseType(ResponseType.bytes)
  Future<Uint8List> file(@Path() String child, @Path() String file);

  @POST('children/{child}/privacy/delete')
  Future<DeletionReceipt> deleteChild(
    @Path() String child,
    @Body() ChildDelete value,
  );
}

// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'api.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$ApiAgentEvent {





@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is ApiAgentEvent);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'ApiAgentEvent()';
}


}

/// @nodoc
class $ApiAgentEventCopyWith<$Res>  {
$ApiAgentEventCopyWith(ApiAgentEvent _, $Res Function(ApiAgentEvent) __);
}


/// Adds pattern-matching-related methods to [ApiAgentEvent].
extension ApiAgentEventPatterns on ApiAgentEvent {
/// A variant of `map` that fallback to returning `orElse`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( ApiAgentEvent_Status value)?  status,TResult Function( ApiAgentEvent_FaceState value)?  faceState,TResult Function( ApiAgentEvent_UserSaved value)?  userSaved,TResult Function( ApiAgentEvent_CompactingStarted value)?  compactingStarted,TResult Function( ApiAgentEvent_CompactionCreated value)?  compactionCreated,TResult Function( ApiAgentEvent_BudgetUpdated value)?  budgetUpdated,TResult Function( ApiAgentEvent_ToolCallStarted value)?  toolCallStarted,TResult Function( ApiAgentEvent_ToolApprovalRequired value)?  toolApprovalRequired,TResult Function( ApiAgentEvent_ToolCallFinished value)?  toolCallFinished,TResult Function( ApiAgentEvent_TextDelta value)?  textDelta,TResult Function( ApiAgentEvent_ReasoningDelta value)?  reasoningDelta,TResult Function( ApiAgentEvent_Usage value)?  usage,TResult Function( ApiAgentEvent_AssistantSaved value)?  assistantSaved,TResult Function( ApiAgentEvent_Error value)?  error,TResult Function( ApiAgentEvent_Done value)?  done,required TResult orElse(),}){
final _that = this;
switch (_that) {
case ApiAgentEvent_Status() when status != null:
return status(_that);case ApiAgentEvent_FaceState() when faceState != null:
return faceState(_that);case ApiAgentEvent_UserSaved() when userSaved != null:
return userSaved(_that);case ApiAgentEvent_CompactingStarted() when compactingStarted != null:
return compactingStarted(_that);case ApiAgentEvent_CompactionCreated() when compactionCreated != null:
return compactionCreated(_that);case ApiAgentEvent_BudgetUpdated() when budgetUpdated != null:
return budgetUpdated(_that);case ApiAgentEvent_ToolCallStarted() when toolCallStarted != null:
return toolCallStarted(_that);case ApiAgentEvent_ToolApprovalRequired() when toolApprovalRequired != null:
return toolApprovalRequired(_that);case ApiAgentEvent_ToolCallFinished() when toolCallFinished != null:
return toolCallFinished(_that);case ApiAgentEvent_TextDelta() when textDelta != null:
return textDelta(_that);case ApiAgentEvent_ReasoningDelta() when reasoningDelta != null:
return reasoningDelta(_that);case ApiAgentEvent_Usage() when usage != null:
return usage(_that);case ApiAgentEvent_AssistantSaved() when assistantSaved != null:
return assistantSaved(_that);case ApiAgentEvent_Error() when error != null:
return error(_that);case ApiAgentEvent_Done() when done != null:
return done(_that);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// Callbacks receives the raw object, upcasted.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case final Subclass2 value:
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( ApiAgentEvent_Status value)  status,required TResult Function( ApiAgentEvent_FaceState value)  faceState,required TResult Function( ApiAgentEvent_UserSaved value)  userSaved,required TResult Function( ApiAgentEvent_CompactingStarted value)  compactingStarted,required TResult Function( ApiAgentEvent_CompactionCreated value)  compactionCreated,required TResult Function( ApiAgentEvent_BudgetUpdated value)  budgetUpdated,required TResult Function( ApiAgentEvent_ToolCallStarted value)  toolCallStarted,required TResult Function( ApiAgentEvent_ToolApprovalRequired value)  toolApprovalRequired,required TResult Function( ApiAgentEvent_ToolCallFinished value)  toolCallFinished,required TResult Function( ApiAgentEvent_TextDelta value)  textDelta,required TResult Function( ApiAgentEvent_ReasoningDelta value)  reasoningDelta,required TResult Function( ApiAgentEvent_Usage value)  usage,required TResult Function( ApiAgentEvent_AssistantSaved value)  assistantSaved,required TResult Function( ApiAgentEvent_Error value)  error,required TResult Function( ApiAgentEvent_Done value)  done,}){
final _that = this;
switch (_that) {
case ApiAgentEvent_Status():
return status(_that);case ApiAgentEvent_FaceState():
return faceState(_that);case ApiAgentEvent_UserSaved():
return userSaved(_that);case ApiAgentEvent_CompactingStarted():
return compactingStarted(_that);case ApiAgentEvent_CompactionCreated():
return compactionCreated(_that);case ApiAgentEvent_BudgetUpdated():
return budgetUpdated(_that);case ApiAgentEvent_ToolCallStarted():
return toolCallStarted(_that);case ApiAgentEvent_ToolApprovalRequired():
return toolApprovalRequired(_that);case ApiAgentEvent_ToolCallFinished():
return toolCallFinished(_that);case ApiAgentEvent_TextDelta():
return textDelta(_that);case ApiAgentEvent_ReasoningDelta():
return reasoningDelta(_that);case ApiAgentEvent_Usage():
return usage(_that);case ApiAgentEvent_AssistantSaved():
return assistantSaved(_that);case ApiAgentEvent_Error():
return error(_that);case ApiAgentEvent_Done():
return done(_that);}
}
/// A variant of `map` that fallback to returning `null`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( ApiAgentEvent_Status value)?  status,TResult? Function( ApiAgentEvent_FaceState value)?  faceState,TResult? Function( ApiAgentEvent_UserSaved value)?  userSaved,TResult? Function( ApiAgentEvent_CompactingStarted value)?  compactingStarted,TResult? Function( ApiAgentEvent_CompactionCreated value)?  compactionCreated,TResult? Function( ApiAgentEvent_BudgetUpdated value)?  budgetUpdated,TResult? Function( ApiAgentEvent_ToolCallStarted value)?  toolCallStarted,TResult? Function( ApiAgentEvent_ToolApprovalRequired value)?  toolApprovalRequired,TResult? Function( ApiAgentEvent_ToolCallFinished value)?  toolCallFinished,TResult? Function( ApiAgentEvent_TextDelta value)?  textDelta,TResult? Function( ApiAgentEvent_ReasoningDelta value)?  reasoningDelta,TResult? Function( ApiAgentEvent_Usage value)?  usage,TResult? Function( ApiAgentEvent_AssistantSaved value)?  assistantSaved,TResult? Function( ApiAgentEvent_Error value)?  error,TResult? Function( ApiAgentEvent_Done value)?  done,}){
final _that = this;
switch (_that) {
case ApiAgentEvent_Status() when status != null:
return status(_that);case ApiAgentEvent_FaceState() when faceState != null:
return faceState(_that);case ApiAgentEvent_UserSaved() when userSaved != null:
return userSaved(_that);case ApiAgentEvent_CompactingStarted() when compactingStarted != null:
return compactingStarted(_that);case ApiAgentEvent_CompactionCreated() when compactionCreated != null:
return compactionCreated(_that);case ApiAgentEvent_BudgetUpdated() when budgetUpdated != null:
return budgetUpdated(_that);case ApiAgentEvent_ToolCallStarted() when toolCallStarted != null:
return toolCallStarted(_that);case ApiAgentEvent_ToolApprovalRequired() when toolApprovalRequired != null:
return toolApprovalRequired(_that);case ApiAgentEvent_ToolCallFinished() when toolCallFinished != null:
return toolCallFinished(_that);case ApiAgentEvent_TextDelta() when textDelta != null:
return textDelta(_that);case ApiAgentEvent_ReasoningDelta() when reasoningDelta != null:
return reasoningDelta(_that);case ApiAgentEvent_Usage() when usage != null:
return usage(_that);case ApiAgentEvent_AssistantSaved() when assistantSaved != null:
return assistantSaved(_that);case ApiAgentEvent_Error() when error != null:
return error(_that);case ApiAgentEvent_Done() when done != null:
return done(_that);case _:
  return null;

}
}
/// A variant of `when` that fallback to an `orElse` callback.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function( String message)?  status,TResult Function( ApiRobotHeadState state)?  faceState,TResult Function( PlatformInt64 seq,  String content,  PlatformInt64 createdAt)?  userSaved,TResult Function()?  compactingStarted,TResult Function( ApiCompaction compaction)?  compactionCreated,TResult Function( ApiContextBudgetReport report)?  budgetUpdated,TResult Function( String callId,  String toolName,  String argsJson)?  toolCallStarted,TResult Function( String callId,  String toolName,  String summary,  String argsJson,  String? diffPreview)?  toolApprovalRequired,TResult Function( String callId,  String toolName,  bool ok,  String output,  String? diffPreview,  PlatformInt64 seq)?  toolCallFinished,TResult Function( String delta)?  textDelta,TResult Function( String delta)?  reasoningDelta,TResult Function( int promptTokens,  int completionTokens)?  usage,TResult Function( PlatformInt64 seq)?  assistantSaved,TResult Function( String message)?  error,TResult Function()?  done,required TResult orElse(),}) {final _that = this;
switch (_that) {
case ApiAgentEvent_Status() when status != null:
return status(_that.message);case ApiAgentEvent_FaceState() when faceState != null:
return faceState(_that.state);case ApiAgentEvent_UserSaved() when userSaved != null:
return userSaved(_that.seq,_that.content,_that.createdAt);case ApiAgentEvent_CompactingStarted() when compactingStarted != null:
return compactingStarted();case ApiAgentEvent_CompactionCreated() when compactionCreated != null:
return compactionCreated(_that.compaction);case ApiAgentEvent_BudgetUpdated() when budgetUpdated != null:
return budgetUpdated(_that.report);case ApiAgentEvent_ToolCallStarted() when toolCallStarted != null:
return toolCallStarted(_that.callId,_that.toolName,_that.argsJson);case ApiAgentEvent_ToolApprovalRequired() when toolApprovalRequired != null:
return toolApprovalRequired(_that.callId,_that.toolName,_that.summary,_that.argsJson,_that.diffPreview);case ApiAgentEvent_ToolCallFinished() when toolCallFinished != null:
return toolCallFinished(_that.callId,_that.toolName,_that.ok,_that.output,_that.diffPreview,_that.seq);case ApiAgentEvent_TextDelta() when textDelta != null:
return textDelta(_that.delta);case ApiAgentEvent_ReasoningDelta() when reasoningDelta != null:
return reasoningDelta(_that.delta);case ApiAgentEvent_Usage() when usage != null:
return usage(_that.promptTokens,_that.completionTokens);case ApiAgentEvent_AssistantSaved() when assistantSaved != null:
return assistantSaved(_that.seq);case ApiAgentEvent_Error() when error != null:
return error(_that.message);case ApiAgentEvent_Done() when done != null:
return done();case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// As opposed to `map`, this offers destructuring.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case Subclass2(:final field2):
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function( String message)  status,required TResult Function( ApiRobotHeadState state)  faceState,required TResult Function( PlatformInt64 seq,  String content,  PlatformInt64 createdAt)  userSaved,required TResult Function()  compactingStarted,required TResult Function( ApiCompaction compaction)  compactionCreated,required TResult Function( ApiContextBudgetReport report)  budgetUpdated,required TResult Function( String callId,  String toolName,  String argsJson)  toolCallStarted,required TResult Function( String callId,  String toolName,  String summary,  String argsJson,  String? diffPreview)  toolApprovalRequired,required TResult Function( String callId,  String toolName,  bool ok,  String output,  String? diffPreview,  PlatformInt64 seq)  toolCallFinished,required TResult Function( String delta)  textDelta,required TResult Function( String delta)  reasoningDelta,required TResult Function( int promptTokens,  int completionTokens)  usage,required TResult Function( PlatformInt64 seq)  assistantSaved,required TResult Function( String message)  error,required TResult Function()  done,}) {final _that = this;
switch (_that) {
case ApiAgentEvent_Status():
return status(_that.message);case ApiAgentEvent_FaceState():
return faceState(_that.state);case ApiAgentEvent_UserSaved():
return userSaved(_that.seq,_that.content,_that.createdAt);case ApiAgentEvent_CompactingStarted():
return compactingStarted();case ApiAgentEvent_CompactionCreated():
return compactionCreated(_that.compaction);case ApiAgentEvent_BudgetUpdated():
return budgetUpdated(_that.report);case ApiAgentEvent_ToolCallStarted():
return toolCallStarted(_that.callId,_that.toolName,_that.argsJson);case ApiAgentEvent_ToolApprovalRequired():
return toolApprovalRequired(_that.callId,_that.toolName,_that.summary,_that.argsJson,_that.diffPreview);case ApiAgentEvent_ToolCallFinished():
return toolCallFinished(_that.callId,_that.toolName,_that.ok,_that.output,_that.diffPreview,_that.seq);case ApiAgentEvent_TextDelta():
return textDelta(_that.delta);case ApiAgentEvent_ReasoningDelta():
return reasoningDelta(_that.delta);case ApiAgentEvent_Usage():
return usage(_that.promptTokens,_that.completionTokens);case ApiAgentEvent_AssistantSaved():
return assistantSaved(_that.seq);case ApiAgentEvent_Error():
return error(_that.message);case ApiAgentEvent_Done():
return done();}
}
/// A variant of `when` that fallback to returning `null`
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function( String message)?  status,TResult? Function( ApiRobotHeadState state)?  faceState,TResult? Function( PlatformInt64 seq,  String content,  PlatformInt64 createdAt)?  userSaved,TResult? Function()?  compactingStarted,TResult? Function( ApiCompaction compaction)?  compactionCreated,TResult? Function( ApiContextBudgetReport report)?  budgetUpdated,TResult? Function( String callId,  String toolName,  String argsJson)?  toolCallStarted,TResult? Function( String callId,  String toolName,  String summary,  String argsJson,  String? diffPreview)?  toolApprovalRequired,TResult? Function( String callId,  String toolName,  bool ok,  String output,  String? diffPreview,  PlatformInt64 seq)?  toolCallFinished,TResult? Function( String delta)?  textDelta,TResult? Function( String delta)?  reasoningDelta,TResult? Function( int promptTokens,  int completionTokens)?  usage,TResult? Function( PlatformInt64 seq)?  assistantSaved,TResult? Function( String message)?  error,TResult? Function()?  done,}) {final _that = this;
switch (_that) {
case ApiAgentEvent_Status() when status != null:
return status(_that.message);case ApiAgentEvent_FaceState() when faceState != null:
return faceState(_that.state);case ApiAgentEvent_UserSaved() when userSaved != null:
return userSaved(_that.seq,_that.content,_that.createdAt);case ApiAgentEvent_CompactingStarted() when compactingStarted != null:
return compactingStarted();case ApiAgentEvent_CompactionCreated() when compactionCreated != null:
return compactionCreated(_that.compaction);case ApiAgentEvent_BudgetUpdated() when budgetUpdated != null:
return budgetUpdated(_that.report);case ApiAgentEvent_ToolCallStarted() when toolCallStarted != null:
return toolCallStarted(_that.callId,_that.toolName,_that.argsJson);case ApiAgentEvent_ToolApprovalRequired() when toolApprovalRequired != null:
return toolApprovalRequired(_that.callId,_that.toolName,_that.summary,_that.argsJson,_that.diffPreview);case ApiAgentEvent_ToolCallFinished() when toolCallFinished != null:
return toolCallFinished(_that.callId,_that.toolName,_that.ok,_that.output,_that.diffPreview,_that.seq);case ApiAgentEvent_TextDelta() when textDelta != null:
return textDelta(_that.delta);case ApiAgentEvent_ReasoningDelta() when reasoningDelta != null:
return reasoningDelta(_that.delta);case ApiAgentEvent_Usage() when usage != null:
return usage(_that.promptTokens,_that.completionTokens);case ApiAgentEvent_AssistantSaved() when assistantSaved != null:
return assistantSaved(_that.seq);case ApiAgentEvent_Error() when error != null:
return error(_that.message);case ApiAgentEvent_Done() when done != null:
return done();case _:
  return null;

}
}

}

/// @nodoc


class ApiAgentEvent_Status extends ApiAgentEvent {
  const ApiAgentEvent_Status({required this.message}): super._();
  

 final  String message;

/// Create a copy of ApiAgentEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$ApiAgentEvent_StatusCopyWith<ApiAgentEvent_Status> get copyWith => _$ApiAgentEvent_StatusCopyWithImpl<ApiAgentEvent_Status>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is ApiAgentEvent_Status&&(identical(other.message, message) || other.message == message));
}


@override
int get hashCode {
    return Object.hash(runtimeType,message);
}

@override
String toString() {
    return 'ApiAgentEvent.status(message: $message)';
}


}

/// @nodoc
abstract mixin class $ApiAgentEvent_StatusCopyWith<$Res> implements $ApiAgentEventCopyWith<$Res> {
  factory $ApiAgentEvent_StatusCopyWith(ApiAgentEvent_Status value, $Res Function(ApiAgentEvent_Status) _then) = _$ApiAgentEvent_StatusCopyWithImpl;
@useResult
$Res call({
 String message
});




}
/// @nodoc
class _$ApiAgentEvent_StatusCopyWithImpl<$Res>
    implements $ApiAgentEvent_StatusCopyWith<$Res> {
  _$ApiAgentEvent_StatusCopyWithImpl(this._self, this._then);

  final ApiAgentEvent_Status _self;
  final $Res Function(ApiAgentEvent_Status) _then;

/// Create a copy of ApiAgentEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? message = null,}) {
  return _then(ApiAgentEvent_Status(
message: null == message ? _self.message : message // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class ApiAgentEvent_FaceState extends ApiAgentEvent {
  const ApiAgentEvent_FaceState({required this.state}): super._();
  

 final  ApiRobotHeadState state;

/// Create a copy of ApiAgentEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$ApiAgentEvent_FaceStateCopyWith<ApiAgentEvent_FaceState> get copyWith => _$ApiAgentEvent_FaceStateCopyWithImpl<ApiAgentEvent_FaceState>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is ApiAgentEvent_FaceState&&(identical(other.state, state) || other.state == state));
}


@override
int get hashCode {
    return Object.hash(runtimeType,state);
}

@override
String toString() {
    return 'ApiAgentEvent.faceState(state: $state)';
}


}

/// @nodoc
abstract mixin class $ApiAgentEvent_FaceStateCopyWith<$Res> implements $ApiAgentEventCopyWith<$Res> {
  factory $ApiAgentEvent_FaceStateCopyWith(ApiAgentEvent_FaceState value, $Res Function(ApiAgentEvent_FaceState) _then) = _$ApiAgentEvent_FaceStateCopyWithImpl;
@useResult
$Res call({
 ApiRobotHeadState state
});




}
/// @nodoc
class _$ApiAgentEvent_FaceStateCopyWithImpl<$Res>
    implements $ApiAgentEvent_FaceStateCopyWith<$Res> {
  _$ApiAgentEvent_FaceStateCopyWithImpl(this._self, this._then);

  final ApiAgentEvent_FaceState _self;
  final $Res Function(ApiAgentEvent_FaceState) _then;

/// Create a copy of ApiAgentEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? state = null,}) {
  return _then(ApiAgentEvent_FaceState(
state: null == state ? _self.state : state // ignore: cast_nullable_to_non_nullable
as ApiRobotHeadState,
  ));
}


}

/// @nodoc


class ApiAgentEvent_UserSaved extends ApiAgentEvent {
  const ApiAgentEvent_UserSaved({required this.seq, required this.content, required this.createdAt}): super._();
  

 final  PlatformInt64 seq;
 final  String content;
 final  PlatformInt64 createdAt;

/// Create a copy of ApiAgentEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$ApiAgentEvent_UserSavedCopyWith<ApiAgentEvent_UserSaved> get copyWith => _$ApiAgentEvent_UserSavedCopyWithImpl<ApiAgentEvent_UserSaved>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is ApiAgentEvent_UserSaved&&(identical(other.seq, seq) || other.seq == seq)&&(identical(other.content, content) || other.content == content)&&(identical(other.createdAt, createdAt) || other.createdAt == createdAt));
}


@override
int get hashCode {
    return Object.hash(runtimeType,seq,content,createdAt);
}

@override
String toString() {
    return 'ApiAgentEvent.userSaved(seq: $seq, content: $content, createdAt: $createdAt)';
}


}

/// @nodoc
abstract mixin class $ApiAgentEvent_UserSavedCopyWith<$Res> implements $ApiAgentEventCopyWith<$Res> {
  factory $ApiAgentEvent_UserSavedCopyWith(ApiAgentEvent_UserSaved value, $Res Function(ApiAgentEvent_UserSaved) _then) = _$ApiAgentEvent_UserSavedCopyWithImpl;
@useResult
$Res call({
 PlatformInt64 seq, String content, PlatformInt64 createdAt
});




}
/// @nodoc
class _$ApiAgentEvent_UserSavedCopyWithImpl<$Res>
    implements $ApiAgentEvent_UserSavedCopyWith<$Res> {
  _$ApiAgentEvent_UserSavedCopyWithImpl(this._self, this._then);

  final ApiAgentEvent_UserSaved _self;
  final $Res Function(ApiAgentEvent_UserSaved) _then;

/// Create a copy of ApiAgentEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? seq = null,Object? content = null,Object? createdAt = null,}) {
  return _then(ApiAgentEvent_UserSaved(
seq: null == seq ? _self.seq : seq // ignore: cast_nullable_to_non_nullable
as PlatformInt64,content: null == content ? _self.content : content // ignore: cast_nullable_to_non_nullable
as String,createdAt: null == createdAt ? _self.createdAt : createdAt // ignore: cast_nullable_to_non_nullable
as PlatformInt64,
  ));
}


}

/// @nodoc


class ApiAgentEvent_CompactingStarted extends ApiAgentEvent {
  const ApiAgentEvent_CompactingStarted(): super._();
  






@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is ApiAgentEvent_CompactingStarted);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'ApiAgentEvent.compactingStarted()';
}


}




/// @nodoc


class ApiAgentEvent_CompactionCreated extends ApiAgentEvent {
  const ApiAgentEvent_CompactionCreated({required this.compaction}): super._();
  

 final  ApiCompaction compaction;

/// Create a copy of ApiAgentEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$ApiAgentEvent_CompactionCreatedCopyWith<ApiAgentEvent_CompactionCreated> get copyWith => _$ApiAgentEvent_CompactionCreatedCopyWithImpl<ApiAgentEvent_CompactionCreated>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is ApiAgentEvent_CompactionCreated&&(identical(other.compaction, compaction) || other.compaction == compaction));
}


@override
int get hashCode {
    return Object.hash(runtimeType,compaction);
}

@override
String toString() {
    return 'ApiAgentEvent.compactionCreated(compaction: $compaction)';
}


}

/// @nodoc
abstract mixin class $ApiAgentEvent_CompactionCreatedCopyWith<$Res> implements $ApiAgentEventCopyWith<$Res> {
  factory $ApiAgentEvent_CompactionCreatedCopyWith(ApiAgentEvent_CompactionCreated value, $Res Function(ApiAgentEvent_CompactionCreated) _then) = _$ApiAgentEvent_CompactionCreatedCopyWithImpl;
@useResult
$Res call({
 ApiCompaction compaction
});




}
/// @nodoc
class _$ApiAgentEvent_CompactionCreatedCopyWithImpl<$Res>
    implements $ApiAgentEvent_CompactionCreatedCopyWith<$Res> {
  _$ApiAgentEvent_CompactionCreatedCopyWithImpl(this._self, this._then);

  final ApiAgentEvent_CompactionCreated _self;
  final $Res Function(ApiAgentEvent_CompactionCreated) _then;

/// Create a copy of ApiAgentEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? compaction = null,}) {
  return _then(ApiAgentEvent_CompactionCreated(
compaction: null == compaction ? _self.compaction : compaction // ignore: cast_nullable_to_non_nullable
as ApiCompaction,
  ));
}


}

/// @nodoc


class ApiAgentEvent_BudgetUpdated extends ApiAgentEvent {
  const ApiAgentEvent_BudgetUpdated({required this.report}): super._();
  

 final  ApiContextBudgetReport report;

/// Create a copy of ApiAgentEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$ApiAgentEvent_BudgetUpdatedCopyWith<ApiAgentEvent_BudgetUpdated> get copyWith => _$ApiAgentEvent_BudgetUpdatedCopyWithImpl<ApiAgentEvent_BudgetUpdated>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is ApiAgentEvent_BudgetUpdated&&(identical(other.report, report) || other.report == report));
}


@override
int get hashCode {
    return Object.hash(runtimeType,report);
}

@override
String toString() {
    return 'ApiAgentEvent.budgetUpdated(report: $report)';
}


}

/// @nodoc
abstract mixin class $ApiAgentEvent_BudgetUpdatedCopyWith<$Res> implements $ApiAgentEventCopyWith<$Res> {
  factory $ApiAgentEvent_BudgetUpdatedCopyWith(ApiAgentEvent_BudgetUpdated value, $Res Function(ApiAgentEvent_BudgetUpdated) _then) = _$ApiAgentEvent_BudgetUpdatedCopyWithImpl;
@useResult
$Res call({
 ApiContextBudgetReport report
});




}
/// @nodoc
class _$ApiAgentEvent_BudgetUpdatedCopyWithImpl<$Res>
    implements $ApiAgentEvent_BudgetUpdatedCopyWith<$Res> {
  _$ApiAgentEvent_BudgetUpdatedCopyWithImpl(this._self, this._then);

  final ApiAgentEvent_BudgetUpdated _self;
  final $Res Function(ApiAgentEvent_BudgetUpdated) _then;

/// Create a copy of ApiAgentEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? report = null,}) {
  return _then(ApiAgentEvent_BudgetUpdated(
report: null == report ? _self.report : report // ignore: cast_nullable_to_non_nullable
as ApiContextBudgetReport,
  ));
}


}

/// @nodoc


class ApiAgentEvent_ToolCallStarted extends ApiAgentEvent {
  const ApiAgentEvent_ToolCallStarted({required this.callId, required this.toolName, required this.argsJson}): super._();
  

 final  String callId;
 final  String toolName;
 final  String argsJson;

/// Create a copy of ApiAgentEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$ApiAgentEvent_ToolCallStartedCopyWith<ApiAgentEvent_ToolCallStarted> get copyWith => _$ApiAgentEvent_ToolCallStartedCopyWithImpl<ApiAgentEvent_ToolCallStarted>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is ApiAgentEvent_ToolCallStarted&&(identical(other.callId, callId) || other.callId == callId)&&(identical(other.toolName, toolName) || other.toolName == toolName)&&(identical(other.argsJson, argsJson) || other.argsJson == argsJson));
}


@override
int get hashCode {
    return Object.hash(runtimeType,callId,toolName,argsJson);
}

@override
String toString() {
    return 'ApiAgentEvent.toolCallStarted(callId: $callId, toolName: $toolName, argsJson: $argsJson)';
}


}

/// @nodoc
abstract mixin class $ApiAgentEvent_ToolCallStartedCopyWith<$Res> implements $ApiAgentEventCopyWith<$Res> {
  factory $ApiAgentEvent_ToolCallStartedCopyWith(ApiAgentEvent_ToolCallStarted value, $Res Function(ApiAgentEvent_ToolCallStarted) _then) = _$ApiAgentEvent_ToolCallStartedCopyWithImpl;
@useResult
$Res call({
 String callId, String toolName, String argsJson
});




}
/// @nodoc
class _$ApiAgentEvent_ToolCallStartedCopyWithImpl<$Res>
    implements $ApiAgentEvent_ToolCallStartedCopyWith<$Res> {
  _$ApiAgentEvent_ToolCallStartedCopyWithImpl(this._self, this._then);

  final ApiAgentEvent_ToolCallStarted _self;
  final $Res Function(ApiAgentEvent_ToolCallStarted) _then;

/// Create a copy of ApiAgentEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? callId = null,Object? toolName = null,Object? argsJson = null,}) {
  return _then(ApiAgentEvent_ToolCallStarted(
callId: null == callId ? _self.callId : callId // ignore: cast_nullable_to_non_nullable
as String,toolName: null == toolName ? _self.toolName : toolName // ignore: cast_nullable_to_non_nullable
as String,argsJson: null == argsJson ? _self.argsJson : argsJson // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class ApiAgentEvent_ToolApprovalRequired extends ApiAgentEvent {
  const ApiAgentEvent_ToolApprovalRequired({required this.callId, required this.toolName, required this.summary, required this.argsJson, this.diffPreview}): super._();
  

 final  String callId;
 final  String toolName;
 final  String summary;
 final  String argsJson;
 final  String? diffPreview;

/// Create a copy of ApiAgentEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$ApiAgentEvent_ToolApprovalRequiredCopyWith<ApiAgentEvent_ToolApprovalRequired> get copyWith => _$ApiAgentEvent_ToolApprovalRequiredCopyWithImpl<ApiAgentEvent_ToolApprovalRequired>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is ApiAgentEvent_ToolApprovalRequired&&(identical(other.callId, callId) || other.callId == callId)&&(identical(other.toolName, toolName) || other.toolName == toolName)&&(identical(other.summary, summary) || other.summary == summary)&&(identical(other.argsJson, argsJson) || other.argsJson == argsJson)&&(identical(other.diffPreview, diffPreview) || other.diffPreview == diffPreview));
}


@override
int get hashCode {
    return Object.hash(runtimeType,callId,toolName,summary,argsJson,diffPreview);
}

@override
String toString() {
    return 'ApiAgentEvent.toolApprovalRequired(callId: $callId, toolName: $toolName, summary: $summary, argsJson: $argsJson, diffPreview: $diffPreview)';
}


}

/// @nodoc
abstract mixin class $ApiAgentEvent_ToolApprovalRequiredCopyWith<$Res> implements $ApiAgentEventCopyWith<$Res> {
  factory $ApiAgentEvent_ToolApprovalRequiredCopyWith(ApiAgentEvent_ToolApprovalRequired value, $Res Function(ApiAgentEvent_ToolApprovalRequired) _then) = _$ApiAgentEvent_ToolApprovalRequiredCopyWithImpl;
@useResult
$Res call({
 String callId, String toolName, String summary, String argsJson, String? diffPreview
});




}
/// @nodoc
class _$ApiAgentEvent_ToolApprovalRequiredCopyWithImpl<$Res>
    implements $ApiAgentEvent_ToolApprovalRequiredCopyWith<$Res> {
  _$ApiAgentEvent_ToolApprovalRequiredCopyWithImpl(this._self, this._then);

  final ApiAgentEvent_ToolApprovalRequired _self;
  final $Res Function(ApiAgentEvent_ToolApprovalRequired) _then;

/// Create a copy of ApiAgentEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? callId = null,Object? toolName = null,Object? summary = null,Object? argsJson = null,Object? diffPreview = freezed,}) {
  return _then(ApiAgentEvent_ToolApprovalRequired(
callId: null == callId ? _self.callId : callId // ignore: cast_nullable_to_non_nullable
as String,toolName: null == toolName ? _self.toolName : toolName // ignore: cast_nullable_to_non_nullable
as String,summary: null == summary ? _self.summary : summary // ignore: cast_nullable_to_non_nullable
as String,argsJson: null == argsJson ? _self.argsJson : argsJson // ignore: cast_nullable_to_non_nullable
as String,diffPreview: freezed == diffPreview ? _self.diffPreview : diffPreview // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}


}

/// @nodoc


class ApiAgentEvent_ToolCallFinished extends ApiAgentEvent {
  const ApiAgentEvent_ToolCallFinished({required this.callId, required this.toolName, required this.ok, required this.output, this.diffPreview, required this.seq}): super._();
  

 final  String callId;
 final  String toolName;
 final  bool ok;
 final  String output;
 final  String? diffPreview;
 final  PlatformInt64 seq;

/// Create a copy of ApiAgentEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$ApiAgentEvent_ToolCallFinishedCopyWith<ApiAgentEvent_ToolCallFinished> get copyWith => _$ApiAgentEvent_ToolCallFinishedCopyWithImpl<ApiAgentEvent_ToolCallFinished>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is ApiAgentEvent_ToolCallFinished&&(identical(other.callId, callId) || other.callId == callId)&&(identical(other.toolName, toolName) || other.toolName == toolName)&&(identical(other.ok, ok) || other.ok == ok)&&(identical(other.output, output) || other.output == output)&&(identical(other.diffPreview, diffPreview) || other.diffPreview == diffPreview)&&(identical(other.seq, seq) || other.seq == seq));
}


@override
int get hashCode {
    return Object.hash(runtimeType,callId,toolName,ok,output,diffPreview,seq);
}

@override
String toString() {
    return 'ApiAgentEvent.toolCallFinished(callId: $callId, toolName: $toolName, ok: $ok, output: $output, diffPreview: $diffPreview, seq: $seq)';
}


}

/// @nodoc
abstract mixin class $ApiAgentEvent_ToolCallFinishedCopyWith<$Res> implements $ApiAgentEventCopyWith<$Res> {
  factory $ApiAgentEvent_ToolCallFinishedCopyWith(ApiAgentEvent_ToolCallFinished value, $Res Function(ApiAgentEvent_ToolCallFinished) _then) = _$ApiAgentEvent_ToolCallFinishedCopyWithImpl;
@useResult
$Res call({
 String callId, String toolName, bool ok, String output, String? diffPreview, PlatformInt64 seq
});




}
/// @nodoc
class _$ApiAgentEvent_ToolCallFinishedCopyWithImpl<$Res>
    implements $ApiAgentEvent_ToolCallFinishedCopyWith<$Res> {
  _$ApiAgentEvent_ToolCallFinishedCopyWithImpl(this._self, this._then);

  final ApiAgentEvent_ToolCallFinished _self;
  final $Res Function(ApiAgentEvent_ToolCallFinished) _then;

/// Create a copy of ApiAgentEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? callId = null,Object? toolName = null,Object? ok = null,Object? output = null,Object? diffPreview = freezed,Object? seq = null,}) {
  return _then(ApiAgentEvent_ToolCallFinished(
callId: null == callId ? _self.callId : callId // ignore: cast_nullable_to_non_nullable
as String,toolName: null == toolName ? _self.toolName : toolName // ignore: cast_nullable_to_non_nullable
as String,ok: null == ok ? _self.ok : ok // ignore: cast_nullable_to_non_nullable
as bool,output: null == output ? _self.output : output // ignore: cast_nullable_to_non_nullable
as String,diffPreview: freezed == diffPreview ? _self.diffPreview : diffPreview // ignore: cast_nullable_to_non_nullable
as String?,seq: null == seq ? _self.seq : seq // ignore: cast_nullable_to_non_nullable
as PlatformInt64,
  ));
}


}

/// @nodoc


class ApiAgentEvent_TextDelta extends ApiAgentEvent {
  const ApiAgentEvent_TextDelta({required this.delta}): super._();
  

 final  String delta;

/// Create a copy of ApiAgentEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$ApiAgentEvent_TextDeltaCopyWith<ApiAgentEvent_TextDelta> get copyWith => _$ApiAgentEvent_TextDeltaCopyWithImpl<ApiAgentEvent_TextDelta>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is ApiAgentEvent_TextDelta&&(identical(other.delta, delta) || other.delta == delta));
}


@override
int get hashCode {
    return Object.hash(runtimeType,delta);
}

@override
String toString() {
    return 'ApiAgentEvent.textDelta(delta: $delta)';
}


}

/// @nodoc
abstract mixin class $ApiAgentEvent_TextDeltaCopyWith<$Res> implements $ApiAgentEventCopyWith<$Res> {
  factory $ApiAgentEvent_TextDeltaCopyWith(ApiAgentEvent_TextDelta value, $Res Function(ApiAgentEvent_TextDelta) _then) = _$ApiAgentEvent_TextDeltaCopyWithImpl;
@useResult
$Res call({
 String delta
});




}
/// @nodoc
class _$ApiAgentEvent_TextDeltaCopyWithImpl<$Res>
    implements $ApiAgentEvent_TextDeltaCopyWith<$Res> {
  _$ApiAgentEvent_TextDeltaCopyWithImpl(this._self, this._then);

  final ApiAgentEvent_TextDelta _self;
  final $Res Function(ApiAgentEvent_TextDelta) _then;

/// Create a copy of ApiAgentEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? delta = null,}) {
  return _then(ApiAgentEvent_TextDelta(
delta: null == delta ? _self.delta : delta // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class ApiAgentEvent_ReasoningDelta extends ApiAgentEvent {
  const ApiAgentEvent_ReasoningDelta({required this.delta}): super._();
  

 final  String delta;

/// Create a copy of ApiAgentEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$ApiAgentEvent_ReasoningDeltaCopyWith<ApiAgentEvent_ReasoningDelta> get copyWith => _$ApiAgentEvent_ReasoningDeltaCopyWithImpl<ApiAgentEvent_ReasoningDelta>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is ApiAgentEvent_ReasoningDelta&&(identical(other.delta, delta) || other.delta == delta));
}


@override
int get hashCode {
    return Object.hash(runtimeType,delta);
}

@override
String toString() {
    return 'ApiAgentEvent.reasoningDelta(delta: $delta)';
}


}

/// @nodoc
abstract mixin class $ApiAgentEvent_ReasoningDeltaCopyWith<$Res> implements $ApiAgentEventCopyWith<$Res> {
  factory $ApiAgentEvent_ReasoningDeltaCopyWith(ApiAgentEvent_ReasoningDelta value, $Res Function(ApiAgentEvent_ReasoningDelta) _then) = _$ApiAgentEvent_ReasoningDeltaCopyWithImpl;
@useResult
$Res call({
 String delta
});




}
/// @nodoc
class _$ApiAgentEvent_ReasoningDeltaCopyWithImpl<$Res>
    implements $ApiAgentEvent_ReasoningDeltaCopyWith<$Res> {
  _$ApiAgentEvent_ReasoningDeltaCopyWithImpl(this._self, this._then);

  final ApiAgentEvent_ReasoningDelta _self;
  final $Res Function(ApiAgentEvent_ReasoningDelta) _then;

/// Create a copy of ApiAgentEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? delta = null,}) {
  return _then(ApiAgentEvent_ReasoningDelta(
delta: null == delta ? _self.delta : delta // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class ApiAgentEvent_Usage extends ApiAgentEvent {
  const ApiAgentEvent_Usage({required this.promptTokens, required this.completionTokens}): super._();
  

 final  int promptTokens;
 final  int completionTokens;

/// Create a copy of ApiAgentEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$ApiAgentEvent_UsageCopyWith<ApiAgentEvent_Usage> get copyWith => _$ApiAgentEvent_UsageCopyWithImpl<ApiAgentEvent_Usage>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is ApiAgentEvent_Usage&&(identical(other.promptTokens, promptTokens) || other.promptTokens == promptTokens)&&(identical(other.completionTokens, completionTokens) || other.completionTokens == completionTokens));
}


@override
int get hashCode {
    return Object.hash(runtimeType,promptTokens,completionTokens);
}

@override
String toString() {
    return 'ApiAgentEvent.usage(promptTokens: $promptTokens, completionTokens: $completionTokens)';
}


}

/// @nodoc
abstract mixin class $ApiAgentEvent_UsageCopyWith<$Res> implements $ApiAgentEventCopyWith<$Res> {
  factory $ApiAgentEvent_UsageCopyWith(ApiAgentEvent_Usage value, $Res Function(ApiAgentEvent_Usage) _then) = _$ApiAgentEvent_UsageCopyWithImpl;
@useResult
$Res call({
 int promptTokens, int completionTokens
});




}
/// @nodoc
class _$ApiAgentEvent_UsageCopyWithImpl<$Res>
    implements $ApiAgentEvent_UsageCopyWith<$Res> {
  _$ApiAgentEvent_UsageCopyWithImpl(this._self, this._then);

  final ApiAgentEvent_Usage _self;
  final $Res Function(ApiAgentEvent_Usage) _then;

/// Create a copy of ApiAgentEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? promptTokens = null,Object? completionTokens = null,}) {
  return _then(ApiAgentEvent_Usage(
promptTokens: null == promptTokens ? _self.promptTokens : promptTokens // ignore: cast_nullable_to_non_nullable
as int,completionTokens: null == completionTokens ? _self.completionTokens : completionTokens // ignore: cast_nullable_to_non_nullable
as int,
  ));
}


}

/// @nodoc


class ApiAgentEvent_AssistantSaved extends ApiAgentEvent {
  const ApiAgentEvent_AssistantSaved({required this.seq}): super._();
  

 final  PlatformInt64 seq;

/// Create a copy of ApiAgentEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$ApiAgentEvent_AssistantSavedCopyWith<ApiAgentEvent_AssistantSaved> get copyWith => _$ApiAgentEvent_AssistantSavedCopyWithImpl<ApiAgentEvent_AssistantSaved>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is ApiAgentEvent_AssistantSaved&&(identical(other.seq, seq) || other.seq == seq));
}


@override
int get hashCode {
    return Object.hash(runtimeType,seq);
}

@override
String toString() {
    return 'ApiAgentEvent.assistantSaved(seq: $seq)';
}


}

/// @nodoc
abstract mixin class $ApiAgentEvent_AssistantSavedCopyWith<$Res> implements $ApiAgentEventCopyWith<$Res> {
  factory $ApiAgentEvent_AssistantSavedCopyWith(ApiAgentEvent_AssistantSaved value, $Res Function(ApiAgentEvent_AssistantSaved) _then) = _$ApiAgentEvent_AssistantSavedCopyWithImpl;
@useResult
$Res call({
 PlatformInt64 seq
});




}
/// @nodoc
class _$ApiAgentEvent_AssistantSavedCopyWithImpl<$Res>
    implements $ApiAgentEvent_AssistantSavedCopyWith<$Res> {
  _$ApiAgentEvent_AssistantSavedCopyWithImpl(this._self, this._then);

  final ApiAgentEvent_AssistantSaved _self;
  final $Res Function(ApiAgentEvent_AssistantSaved) _then;

/// Create a copy of ApiAgentEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? seq = null,}) {
  return _then(ApiAgentEvent_AssistantSaved(
seq: null == seq ? _self.seq : seq // ignore: cast_nullable_to_non_nullable
as PlatformInt64,
  ));
}


}

/// @nodoc


class ApiAgentEvent_Error extends ApiAgentEvent {
  const ApiAgentEvent_Error({required this.message}): super._();
  

 final  String message;

/// Create a copy of ApiAgentEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$ApiAgentEvent_ErrorCopyWith<ApiAgentEvent_Error> get copyWith => _$ApiAgentEvent_ErrorCopyWithImpl<ApiAgentEvent_Error>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is ApiAgentEvent_Error&&(identical(other.message, message) || other.message == message));
}


@override
int get hashCode {
    return Object.hash(runtimeType,message);
}

@override
String toString() {
    return 'ApiAgentEvent.error(message: $message)';
}


}

/// @nodoc
abstract mixin class $ApiAgentEvent_ErrorCopyWith<$Res> implements $ApiAgentEventCopyWith<$Res> {
  factory $ApiAgentEvent_ErrorCopyWith(ApiAgentEvent_Error value, $Res Function(ApiAgentEvent_Error) _then) = _$ApiAgentEvent_ErrorCopyWithImpl;
@useResult
$Res call({
 String message
});




}
/// @nodoc
class _$ApiAgentEvent_ErrorCopyWithImpl<$Res>
    implements $ApiAgentEvent_ErrorCopyWith<$Res> {
  _$ApiAgentEvent_ErrorCopyWithImpl(this._self, this._then);

  final ApiAgentEvent_Error _self;
  final $Res Function(ApiAgentEvent_Error) _then;

/// Create a copy of ApiAgentEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? message = null,}) {
  return _then(ApiAgentEvent_Error(
message: null == message ? _self.message : message // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class ApiAgentEvent_Done extends ApiAgentEvent {
  const ApiAgentEvent_Done(): super._();
  






@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is ApiAgentEvent_Done);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'ApiAgentEvent.done()';
}


}




// dart format on

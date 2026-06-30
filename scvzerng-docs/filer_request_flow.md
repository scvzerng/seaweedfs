# Filer请求处理流程图

## 总体架构流程

```mermaid
graph TB
    Start([HTTP请求到达]) --> CORS{检查CORS<br/>Origin Header}
    CORS -->|有Origin| CheckOrigin{验证Origin<br/>是否允许}
    CheckOrigin -->|不允许| Forbidden[返回403 Forbidden]
    CheckOrigin -->|允许| SetCORS[设置CORS Headers]
    CORS -->|无Origin| MethodCheck
    SetCORS --> MethodCheck
    
    MethodCheck{请求方法<br/>OPTIONS?}
    MethodCheck -->|是| OptionsResp[返回OPTIONS响应]
    MethodCheck -->|否| ProxyCheck
    
    ProxyCheck{检查是否<br/>代理请求<br/>proxyChunkId?}
    ProxyCheck -->|是| ProxyToVolume[代理到Volume Server]
    ProxyCheck -->|否| AuthCheck
    
    AuthCheck{JWT认证检查<br/>maybeCheckJwtAuthorization}
    AuthCheck -->|认证失败| Unauthorized[返回401 Unauthorized]
    AuthCheck -->|认证成功| RouteMethod{路由到<br/>对应Handler}
    
    RouteMethod -->|GET/HEAD| GetOrHeadHandler
    RouteMethod -->|POST/PUT| PostHandler
    RouteMethod -->|DELETE| DeleteHandler
    RouteMethod -->|其他| MethodNotAllowed[返回405 Method Not Allowed]
    
    style Start fill:#e1f5e1
    style Forbidden fill:#ffcccc
    style Unauthorized fill:#ffcccc
    style MethodNotAllowed fill:#ffcccc
    style OptionsResp fill:#fff4cc
    style ProxyToVolume fill:#fff4cc
```

## GET/HEAD请求详细流程

```mermaid
graph TB
    Start([GetOrHeadHandler]) --> ParsePath[解析URL路径<br/>处理目录斜杠]
    ParsePath --> FindEntry[查找Entry<br/>filer.FindEntry]
    
    FindEntry --> EntryExists{Entry<br/>是否存在?}
    EntryExists -->|不存在| CheckRoot{路径是<br/>根目录/?}
    CheckRoot -->|是| ListDir[listDirectoryHandler]
    CheckRoot -->|否| CheckError{错误类型}
    CheckError -->|ErrNotFound| NotFound[返回404 Not Found]
    CheckError -->|其他错误| InternalError[返回500 Internal Error]
    
    EntryExists -->|存在| CheckDir{是目录?}
    CheckDir -->|是| CheckDisable{禁用目录<br/>列表?}
    CheckDisable -->|是| Forbidden[返回403 Forbidden]
    CheckDisable -->|否| CheckMetadata{metadata<br/>参数?}
    CheckMetadata -->|是| ReturnMeta[返回Entry JSON]
    CheckMetadata -->|否| ListDir
    
    CheckDir -->|否| CheckMeta{metadata<br/>参数?}
    CheckMeta -->|是| CheckResolve{resolveManifest<br/>参数?}
    CheckResolve -->|是| ResolveManifest[解析Chunk Manifest]
    CheckResolve -->|否| ReturnMeta
    ResolveManifest --> ReturnMeta
    
    CheckMeta -->|否| Preconditions[检查Preconditions<br/>If-Match/If-None-Match等]
    Preconditions -->|条件不满足| PreconditionFailed[返回412或304]
    Preconditions -->|条件满足| SetHeaders[设置响应Headers<br/>ETag/Content-Type等]
    
    SetHeaders --> CheckMethod{请求方法<br/>HEAD?}
    CheckMethod -->|是| SetContentLength[设置Content-Length<br/>返回响应]
    CheckMethod -->|否| RangeRequest[处理Range请求]
    
    RangeRequest --> CheckContent{内容在<br/>内存中?}
    CheckContent -->|是| WriteContent[直接写入内容]
    CheckContent -->|否| CheckRemote{远程<br/>对象?}
    
    CheckRemote -->|是| CacheRemote[缓存远程对象<br/>到本地集群]
    CheckRemote -->|否| PrepareStream
    CacheRemote --> CacheCheck{缓存<br/>成功?}
    CacheCheck -->|失败| CacheError[返回503或404]
    CacheCheck -->|成功| PrepareStream
    
    PrepareStream[准备流式传输<br/>PrepareStreamContentWithPrefetch]
    PrepareStream --> StreamContent[流式传输内容到客户端]
    
    WriteContent --> End([响应完成])
    StreamContent --> End
    SetContentLength --> End
    ReturnMeta --> End
    ListDir --> End
    OptionsResp --> End([响应完成])
    ProxyToVolume --> End
    NotFound --> End([响应完成])
    InternalError --> End
    Forbidden --> End
    PreconditionFailed --> End
    
    style Start fill:#e1f5e1
    style End fill:#e1f5e1
    style NotFound fill:#ffcccc
    style InternalError fill:#ffcccc
    style Forbidden fill:#ffcccc
    style PreconditionFailed fill:#ffcccc
    style CacheError fill:#ffcccc
```

## POST/PUT请求详细流程

```mermaid
graph TB
    Start([POST/PUT请求]) --> CheckLimit{检查并发限制<br/>inFlightData/Uploads}
    CheckLimit -->|超过限制| WaitLimit[等待条件变量<br/>inFlightDataLimitCond.Wait]
    WaitLimit --> CheckLimit
    CheckLimit -->|未超过限制| IncrCount[增加计数器<br/>inFlightUploads<br/>inFlightDataSize]
    
    IncrCount --> CheckTagging{检查tagging<br/>参数?}
    CheckTagging -->|PUT请求+tagging| PutTagging[PutTaggingHandler]
    CheckTagging -->|否则| PostHandler[PostHandler]
    
    PostHandler --> ParseUpload[解析上传请求<br/>ParseUpload]
    ParseUpload --> CheckUpload{解析<br/>成功?}
    CheckUpload -->|失败| UploadError[返回400 Bad Request]
    CheckUpload -->|成功| AssignVolume[分配Volume<br/>operation.Assign]
    
    AssignVolume --> AssignCheck{分配<br/>成功?}
    AssignCheck -->|失败| AssignError[返回500 Internal Error]
    AssignCheck -->|成功| UploadToVolume[上传到Volume Server<br/>uploader.UploadData]
    
    UploadToVolume --> UploadResult{上传<br/>结果}
    UploadResult -->|失败| UploadVolError[返回500 Internal Error]
    UploadResult -->|成功| SaveMetadata[保存元数据<br/>到Filer]
    
    SaveMetadata --> SaveCheck{保存<br/>成功?}
    SaveCheck -->|失败| SaveError[返回500 Internal Error]
    SaveCheck -->|成功| SuccessResp[返回成功响应<br/>文件ID/URL等]
    
    PutTagging --> End([响应完成])
    SuccessResp --> End
    UploadError --> End([响应完成])
    AssignError --> End
    UploadVolError --> End
    SaveError --> End
    
    IncrCount --> Defer[设置defer<br/>减少计数器]
    Defer --> CheckTagging
    
    style Start fill:#e1f5e1
    style End fill:#e1f5e1
    style UploadError fill:#ffcccc
    style AssignError fill:#ffcccc
    style UploadVolError fill:#ffcccc
    style SaveError fill:#ffcccc
```

## DELETE请求详细流程

```mermaid
graph TB
    Start([DELETE请求]) --> CheckTagging{检查tagging<br/>参数?}
    CheckTagging -->|是| DeleteTagging[DeleteTaggingHandler]
    CheckTagging -->|否| DeleteHandler[DeleteHandler]
    
    DeleteHandler --> CheckPath{路径是<br/>目录?}
    CheckPath -->|是| CheckRecursive{递归<br/>参数?}
    CheckRecursive -->|否| DeleteError[返回错误<br/>需要递归标志]
    CheckRecursive -->|是| ListEntries[列出目录下<br/>所有Entry]
    
    ListEntries --> DeleteLoop[循环删除<br/>每个Entry]
    CheckPath -->|否| FindEntry[查找Entry]
    
    FindEntry --> EntryExists{Entry<br/>存在?}
    EntryExists -->|否| NotFound[返回404 Not Found]
    EntryExists -->|是| CheckRemote{远程<br/>对象?}
    
    CheckRemote -->|是| DeleteRemote[删除远程对象<br/>如S3对象]
    CheckRemote -->|否| DeleteChunks
    DeleteRemote --> DeleteChunks[删除Chunks<br/>从Volume Server]
    
    DeleteChunks --> DeleteMeta[删除元数据<br/>从Filer Store]
    DeleteMeta --> SuccessResp[返回成功响应]
    
    DeleteTagging --> End([响应完成])
    SuccessResp --> End
    DeleteError --> End([响应完成])
    NotFound --> End
    
    style Start fill:#e1f5e1
    style End fill:#e1f5e1
    style DeleteError fill:#ffcccc
    style NotFound fill:#ffcccc
```

## Range请求处理流程

```mermaid
graph TB
    Start([ProcessRangeRequest]) --> CheckRange{检查Range<br/>Header}
    CheckRange -->|无Range| FullContent[返回完整内容]
    CheckRange -->|有Range| ParseRange[解析Range请求]
    
    ParseRange --> ParseCheck{解析<br/>成功?}
    ParseCheck -->|失败| RangeError[返回416<br/>Range Not Satisfiable]
    ParseCheck -->|成功| CheckRangeSize{Range总和<br/>超过文件大小?}
    
    CheckRangeSize -->|是| IgnoreRange[忽略Range<br/>返回完整内容]
    CheckRangeSize -->|否| CheckRangeCount{Range<br/>数量}
    
    CheckRangeCount -->|0个| NoRange[不返回内容]
    CheckRangeCount -->|1个| SingleRange[处理单个Range]
    CheckRangeCount -->|多个| MultiRange[处理多个Range]
    
    SingleRange --> SetRangeHeaders[设置Content-Range<br/>Content-Length]
    SetRangeHeaders --> PrepareWrite[准备写入函数<br/>prepareWriteFn]
    PrepareWrite --> WritePartial[写入部分内容<br/>返回206]
    
    MultiRange --> PrepareMultipart[准备Multipart<br/>响应]
    PrepareMultipart --> LoopRanges[循环处理<br/>每个Range]
    LoopRanges --> WriteMultipart[写入Multipart<br/>响应体<br/>返回206]
    
    FullContent --> End([响应完成])
    IgnoreRange --> End
    NoRange --> End
    WritePartial --> End
    WriteMultipart --> End
    RangeError --> End([响应完成])
    
    style Start fill:#e1f5e1
    style End fill:#e1f5e1
    style RangeError fill:#ffcccc
```

## 目录列表详细流程

```mermaid
graph TB
    Start([listDirectoryHandler]) --> CheckExpose{ExposeDirectoryData<br/>配置?}
    CheckExpose -->|false| Forbidden[返回403 Forbidden]
    CheckExpose -->|true| ParseParams[解析参数<br/>limit/lastFileName<br/>namePattern等]
    
    ParseParams --> ListDir[列出目录<br/>ListDirectoryEntries]
    ListDir --> ListCheck{列出<br/>成功?}
    ListCheck -->|失败| NotFound[返回404 Not Found]
    ListCheck -->|成功| CheckAccept{Accept Header<br/>是JSON?}
    
    CheckAccept -->|是| ReturnJSON[返回JSON格式<br/>目录列表]
    CheckAccept -->|否| RenderUI[渲染HTML UI<br/>StatusTpl]
    
    ReturnJSON --> End([响应完成])
    RenderUI --> End
    Forbidden --> End([响应完成])
    NotFound --> End
    
    style Start fill:#e1f5e1
    style End fill:#e1f5e1
    style Forbidden fill:#ffcccc
    style NotFound fill:#ffcccc
```

## JWT认证流程

```mermaid
graph TB
    Start([maybeCheckJwtAuthorization]) --> CheckPath{路径是/<br/>且读请求?}
    CheckPath -->|是| AllowAccess[允许访问]
    CheckPath -->|否| CheckKey{检查<br/>SigningKey}
    
    CheckKey -->|无Key| AllowAccess
    CheckKey -->|有Key| GetToken[从请求中<br/>获取JWT Token]
    
    GetToken --> TokenExists{Token<br/>存在?}
    TokenExists -->|否| DenyAccess[拒绝访问<br/>返回false]
    TokenExists -->|是| DecodeToken[解码Token<br/>DecodeJwt]
    
    DecodeToken --> DecodeCheck{解码<br/>成功?}
    DecodeCheck -->|失败| DenyAccess
    DecodeCheck -->|成功| ValidateToken{Token<br/>有效?}
    
    ValidateToken -->|无效| DenyAccess
    ValidateToken -->|有效| CheckClaims[检查Claims<br/>AllowedPrefixes<br/>AllowedMethods]
    
    CheckClaims --> CheckPrefix{检查路径<br/>前缀匹配}
    CheckPrefix -->|不匹配| DenyAccess
    CheckPrefix -->|匹配| CheckMethod{检查<br/>AllowedMethods}
    
    CheckMethod -->|不匹配| DenyAccess
    CheckMethod -->|匹配或未限制| AllowAccess
    
    AllowAccess --> End([返回true])
    DenyAccess --> End2([返回false])
    
    style Start fill:#e1f5e1
    style End fill:#e1f5e1
    style End2 fill:#ffcccc
    style DenyAccess fill:#ffcccc
```

## 流式内容传输流程

```mermaid
graph TB
    Start([PrepareStreamContentWithPrefetch]) --> GetChunks[获取FileChunks]
    GetChunks --> ViewFromChunks[创建ViewFromChunks<br/>定位需要的chunks]
    
    ViewFromChunks --> LookupVolume[查找Volume Server<br/>LookupFileIdFunction]
    LookupVolume --> Prefetch[预取数据<br/>prefetchAhead个chunk]
    
    Prefetch --> CreateReader[创建DataReader<br/>准备读取]
    CreateReader --> StartStream[开始流式传输<br/>逐个chunk读取]
    
    StartStream --> LoopChunks{还有<br/>chunks?}
    LoopChunks -->|否| End([传输完成])
    LoopChunks -->|是| GetChunkData[从Volume Server<br/>获取chunk数据]
    
    GetChunkData --> Throttle{限速<br/>DownloadMaxBytesPs?}
    Throttle -->|是| ApplyThrottle[应用限速<br/>token bucket]
    Throttle -->|否| WriteData
    ApplyThrottle --> WriteData[写入到<br/>ResponseWriter]
    
    WriteData --> LoopChunks
    
    style Start fill:#e1f5e1
    style End fill:#e1f5e1
```

## 远程对象缓存流程

```mermaid
graph TB
    Start([CacheRemoteObjectToLocalCluster]) --> CheckRemote{Entry是<br/>IsInRemoteOnly?}
    CheckRemote -->|否| ReturnLocal[返回本地chunks]
    CheckRemote -->|是| GetPath[获取目录和文件名]
    
    GetPath --> SendRequest[发送gRPC请求<br/>CacheRemoteObjectToLocalCluster]
    SendRequest --> CheckCache{缓存<br/>结果}
    
    CheckCache -->|成功| ReturnCached[返回缓存的<br/>chunks]
    CheckCache -->|Entry不存在| NotFound[返回ErrNotFound]
    CheckCache -->|缓存中| CacheNotReady[返回ErrCacheNotReady]
    CheckCache -->|其他错误| CacheError[返回错误]
    
    ReturnLocal --> End([成功])
    ReturnCached --> End
    NotFound --> End2([404错误])
    CacheNotReady --> End3([503错误<br/>带Retry-After])
    CacheError --> End4([错误])
    
    style Start fill:#e1f5e1
    style End fill:#e1f5e1
    style End2 fill:#ffcccc
    style End3 fill:#fff4cc
    style End4 fill:#ffcccc
```

## Preconditions检查流程

```mermaid
graph TB
    Start([checkPreconditions]) --> GetETag[计算Entry的ETag]
    GetETag --> SetLastModified[设置Last-Modified Header]
    
    SetLastModified --> CheckIfMatch{If-Match<br/>Header存在?}
    CheckIfMatch -->|是| CompareMatch{ETag<br/>匹配?}
    CompareMatch -->|否| Return412[返回412<br/>Precondition Failed]
    CompareMatch -->|是| CheckIfNoneMatch
    
    CheckIfMatch -->|否| CheckIfUnmodified{If-Unmodified-Since<br/>存在?}
    CheckIfUnmodified -->|是| ParseUnmodified[解析时间]
    ParseUnmodified --> CompareUnmodified{文件修改时间<br/>晚于指定时间?}
    CompareUnmodified -->|是| Return412
    CompareUnmodified -->|否| CheckIfNoneMatch
    
    CheckIfUnmodified -->|否| CheckIfNoneMatch{If-None-Match<br/>Header存在?}
    CheckIfNoneMatch -->|是| CompareNoneMatch{ETag<br/>匹配?}
    CompareNoneMatch -->|是| Return304[返回304<br/>Not Modified]
    CompareNoneMatch -->|否| Continue
    
    CheckIfNoneMatch -->|否| CheckIfModified{If-Modified-Since<br/>存在?}
    CheckIfModified -->|是| ParseModified[解析时间]
    ParseModified --> CompareModified{文件修改时间<br/>不晚于指定时间?}
    CompareModified -->|是| Return304
    CompareModified -->|否| Continue
    
    CheckIfModified -->|否| Continue[继续处理请求]
    
    Return412 --> End([返回true<br/>终止请求])
    Return304 --> End
    Continue --> End2([返回false<br/>继续处理])
    
    style Start fill:#e1f5e1
    style End fill:#ffcccc
    style End2 fill:#e1f5e1
```

## 关键组件说明

### 1. 主要Handler函数
- **filerHandler**: 主入口handler，处理所有HTTP请求
- **readonlyFilerHandler**: 只读模式handler
- **GetOrHeadHandler**: 处理GET和HEAD请求
- **PostHandler**: 处理POST和PUT上传请求
- **DeleteHandler**: 处理DELETE请求
- **listDirectoryHandler**: 处理目录列表请求

### 2. 重要数据结构
- **Entry**: 文件或目录的元数据信息
- **FileChunk**: 文件的数据块信息
- **FullPath**: 文件的完整路径

### 3. 关键流程
- **JWT认证**: 验证请求的合法性和权限
- **Range请求**: 支持断点续传和部分内容请求
- **流式传输**: 高效传输大文件，支持预取和限速
- **远程对象缓存**: 将远程存储（如S3）的对象缓存到本地

### 4. 错误处理
- **404 Not Found**: 文件或目录不存在
- **403 Forbidden**: 权限不足或功能被禁用
- **401 Unauthorized**: JWT认证失败
- **412 Precondition Failed**: 条件请求不满足
- **304 Not Modified**: 文件未修改（缓存有效）
- **416 Range Not Satisfiable**: Range请求无效
- **500 Internal Server Error**: 服务器内部错误
- **503 Service Unavailable**: 服务暂时不可用（如缓存未就绪）

### 5. 性能优化
- **并发控制**: 限制同时上传的文件数和数据量
- **预取机制**: 提前获取后续的chunks
- **限速控制**: 控制下载速度
- **缓存机制**: 缓存远程对象到本地集群
- **流式传输**: 边读边传，减少内存占用
# S3 API 图片处理功能说明（含预签名 URL 支持）

## 功能概述

现在 S3 API 支持图片处理功能，可以通过 S3 接口进行图片缩放、裁剪等操作。**重要特性：支持预签名 URL 的动态图片处理参数添加，不影响签名验证。**

## 支持的处理参数

- `width`: 图片宽度调整
- `height`: 图片高度调整
- `crop_x1`: 裁剪起始X坐标
- `crop_y1`: 裁剪起始Y坐标
- `crop_x2`: 裁剪结束X坐标
- `crop_y2`: 裁剪结束Y坐标

## 预签名 URL 使用方式

这是最重要的功能：**前端可以在预签名 URL 后动态添加图片处理参数，不会影响签名验证**

### 工作流程

1. 后端生成预签名 URL（不包含图片处理参数）
   ```python
   # 使用 AWS SDK 生成预签名 URL
   import boto3
   
   s3 = boto3.client('s3')
   presigned_url = s3.generate_presigned_url(
       'get_object',
       Params={'Bucket': 'mybucket', 'Key': 'image.jpg'},
       ExpiresIn=3600
   )
   # 结果：http://s3-server/bucket/image.jpg?X-Amz-Algorithm=AWS4-HMAC-SHA256&X-Amz-Credential=...
   ```

2. 前端收到预签名 URL 后，动态添加图片处理参数
   ```javascript
   // 前端可以根据用户需求动态添加处理参数
   const originalPresignedUrl = 'http://s3-server/bucket/image.jpg?X-Amz-Algorithm=...';
   
   // 用户选择缩放到宽度 300px
   const processedUrl = originalPresignedUrl + '&width=300';
   
   // 或者同时调整宽度和高度
   const processedUrl = originalPresignedUrl + '&width=300&height=200';
   
   // 或者裁剪图片
   const processedUrl = originalPresignedUrl + '&crop_x1=0&crop_y1=0&crop_x2=100&crop_y2=100';
   
   // 直接使用，签名验证不会失败！
   fetch(processedUrl).then(response => response.blob());
   ```

### 实际应用示例

```html
<!-- HTML: 图片缩放控件 -->
<img id="preview" />
<input type="range" id="widthSlider" min="100" max="800" value="300" />
<button id="applyResize">应用缩放</button>

<script>
const presignedUrl = 'http://s3-server/bucket/image.jpg?X-Amz-Algorithm=...';
const previewImg = document.getElementById('preview');
const widthSlider = document.getElementById('widthSlider');

document.getElementById('applyResize').onclick = () => {
    // 动态添加 width 参数到预签名 URL
    const processedUrl = `${presignedUrl}&width=${widthSlider.value}`;
    previewImg.src = processedUrl;  // 签名验证会成功！
};
</script>
```

### 为什么不会影响签名？

我们修改了 S3 API 的签名验证逻辑：

1. **在签名验证时过滤掉图片处理参数**
2. **图片处理参数不影响签名计算**
3. **保持原始预签名 URL 的签名有效性**

具体修改：
- [auth_signature_v4.go](file:///c:/Users/Zhangyemin/Desktop/hubao/seaweedfs/weed/s3api/auth_signature_v4.go#L601-L626): V4 签名验证过滤图片处理参数
- [auth_signature_v2.go](file:///c:/Users/Zhangyemin/Desktop/hubao/seaweedfs/weed/s3api/auth_signature_v2.go#L227-L247): V2 签名验证过滤图片处理参数

## 通过 S3 HTTP API（非预签名）

```bash
# 调整图片宽度为 300px
curl "http://s3-server:8333/bucket/image.jpg?width=300"

# 调整图片大小为 300x200
curl "http://s3-server:8333/bucket/image.jpg?width=300&height=200"

# 裁剪图片（从坐标 0,0 到 100,100）
curl "http://s3-server:8333/bucket/image.jpg?crop_x1=0&crop_y1=0&crop_x2=100&crop_y2=100"
```

## 支持的图片格式

- PNG (.png)
- JPEG (.jpg, .jpeg)
- GIF (.gif)
- WebP (.webp)

## 安全性考虑

### 图片处理参数不参与签名验证的原因：

1. **功能性考虑**：图片处理是客户端的展示需求，不改变原始数据
2. **安全性**：只允许读取操作，不会修改或删除原始文件
3. **灵活性**：前端可以根据不同设备（手机、平板、桌面）动态调整图片大小
4. **性能优化**：避免为每种尺寸都生成新的预签名 URL

### 安全限制：

- 图片处理参数只能用于 GET/HEAD 请求（读取操作）
- 只对单 chunk 文件生效（大多数图片文件）
- 不影响文件上传或修改的签名验证
- Volume Server 负责实际的图片处理，保持原始文件不变

## 实现细节

### 修改的文件

1. **weed/s3api/auth_signature_v4.go** (V4 签名验证)
   - 在 `getCanonicalQueryString` 函数中过滤图片处理参数
   - 确保预签名 URL 可以动态添加处理参数

2. **weed/s3api/auth_signature_v2.go** (V2 签名验证)
   - 在签名计算时过滤图片处理参数
   - 支持 V2 签名的预签名 URL

3. **weed/s3api/s3api_object_handlers.go**
   - 添加图片处理参数检测逻辑
   - 代理到 Volume Server 进行图片处理

4. **weed/s3api/s3api_image_proxy.go**（新增）
   - 图片处理请求的代理实现

### 工作流程

1. 前端收到预签名 URL（不包含图片处理参数）
2. 前端根据需求动态添加 width/height/crop 参数
3. S3 API 接收请求，进行签名验证（忽略图片处理参数）
4. 签名验证成功，检测到图片处理参数
5. 代理到 Volume Server 进行图片处理
6. 返回处理后的图片，保持 S3 响应头

## 性能考虑

- 直接代理到 Volume Server，避免通过 Filer 中转
- Volume Server 使用高效的图片处理库
- 支持并发请求处理
- 保留原始文件的元数据

## 与 Filer API 的对比

### Filer API（原有功能）
- 直接通过 Filer Server 访问
- URL: `http://filer-server:8888/path/to/image.jpg?width=300`

### S3 API（新增功能）
- 通过 S3 协议访问
- URL: `http://s3-server:8333/bucket/image.jpg?width=300`
- 完全兼容 AWS S3 SDK 和工具
- **支持预签名 URL 动态添加处理参数**

## 测试示例

### 测试预签名 URL

```bash
# 1. 生成预签名 URL（AWS CLI）
aws s3 presign s3://mybucket/image.jpg --expires-in 3600

# 得到预签名 URL：
# http://s3-server/mybucket/image.jpg?X-Amz-Algorithm=AWS4-HMAC-SHA256&...

# 2. 在预签名 URL 后添加图片处理参数
curl "http://s3-server/mybucket/image.jpg?X-Amz-Algorithm=AWS4-HMAC-SHA256&...&width=300" > resized.jpg

# 3. 签名验证会成功，图片会被缩放
```

### 测试直接访问

```bash
# 上传图片
aws s3 cp image.jpg s3://mybucket/image.jpg

# 获取缩放后的图片（宽度 300px）
curl "http://localhost:8333/mybucket/image.jpg?width=300" > resized.jpg

# 验证文件大小
ls -lh *.jpg
```

## 注意事项

- 图片处理参数区分大小写（建议使用小写）
- 确保文件扩展名正确（.jpg, .png 等）
- Volume Server 需要支持图片处理功能（默认启用）
- 处理后的图片不缓存，每次请求都会重新处理
- **预签名 URL 的有效期不受图片处理参数影响**

## 最佳实践

### 推荐：使用预签名 URL + 动态参数

```javascript
// 前端代码示例
function loadImageWithSize(presignedUrl, width, height) {
    // 动态添加参数到预签名 URL
    let processedUrl = presignedUrl;
    if (width) processedUrl += `&width=${width}`;
    if (height) processedUrl += `&height=${height}`;
    
    // 直接使用，无需重新签名
    return fetch(processedUrl);
}

// 使用示例
const presignedUrl = backendApi.getPresignedUrl('image.jpg');
loadImageWithSize(presignedUrl, 300, 200);
```

### 不推荐：为每种尺寸生成不同的预签名 URL

```python
# 不推荐的做法（浪费资源）
url_300 = s3.generate_presigned_url(..., Params={'width': 300})
url_400 = s3.generate_presigned_url(..., Params={'width': 400})
url_500 = s3.generate_presigned_url(..., Params={'width': 500})
```

**推荐做法**：只生成一个基础预签名 URL，前端根据需求动态添加参数。
"""通过 KenAPI 文生图或基于一张参考图生成 PNG。"""

import argparse
import base64
import json
import socket
from getpass import getpass
from io import BytesIO
from ipaddress import ip_address
from pathlib import Path
from urllib.parse import urlsplit

from keyring.backends.Windows import WinVaultKeyring
from PIL import Image
import requests


BASE_URL = 'https://hk.kenapi.kenshi.download/v1'
DEFAULT_MODEL = 'gpt-image-2.6-sunburst'
CREDENTIAL = ('gonghui/kenapi-image', 'api-key')


class GenerationError(Exception):
    """可直接展示给用户的错误消息。"""


def read_response(response, limit):
    with response:
        if response.status_code != 200:
            # 错误正文和签名 URL 可能含敏感信息。
            raise GenerationError(f'服务返回 HTTP {response.status_code}，未自动重试')
        data = bytearray()
        for block in response.iter_content(65536):
            if len(data) + len(block) > limit:
                raise GenerationError('响应过大')
            data.extend(block)
        return data


def image_bytes(item):
    if item.get('b64_json'):
        return base64.b64decode(item['b64_json'].split(',')[-1], validate=True)
    url = item.get('url', '')
    parts = urlsplit(url)
    if parts.scheme != 'https' or not parts.hostname or parts.username or parts.port not in (None, 443):
        raise GenerationError('未收到有效的图片数据或 HTTPS 链接')
    addresses = socket.getaddrinfo(parts.hostname, 443, type=socket.SOCK_STREAM)
    if not all(ip_address(addr[4][0]).is_global for addr in addresses):
        raise GenerationError('拒绝访问非公网图片地址')
    # 下载使用独立会话，绝不附带生图密钥或本机登录信息。
    with requests.Session() as download:
        download.trust_env = False
        response = download.get(url, timeout=(15, 120), stream=True, allow_redirects=False)
        return read_response(response, 48 << 20)


def reference_png(path):
    # 只发送选定图像的像素，去除原文件名、EXIF 和文本元数据。
    with Image.open(path, formats=('PNG', 'JPEG', 'WEBP')) as source:
        image = source.convert('RGBA' if source.has_transparency_data else 'RGB')
        image.info.clear()
        buffer = BytesIO()
        image.save(buffer, 'PNG')
        return buffer.getvalue()


def generate(prompt, output, model=DEFAULT_MODEL, size=None, reference=None):
    if not prompt.strip() or output.suffix.lower() != '.png':
        raise GenerationError('请提供非空提示词和 PNG 输出路径')
    if output.exists() or output.is_symlink():
        raise GenerationError('目标文件已存在，请换用新文件名')
    output.parent.mkdir(parents=True, exist_ok=True)
    key = WinVaultKeyring().get_password(*CREDENTIAL)
    if not key:
        raise GenerationError('本机缺少生图凭据，请使用 --set-key 配置')
    payload = {'model': model, 'prompt': prompt, 'n': 1}
    if size:
        payload['size'] = size
    if reference is None:
        endpoint = BASE_URL + '/images/generations'
        request = {'json': payload}
    else:
        endpoint = BASE_URL + '/images/edits'
        try:
            pixels = reference_png(reference)
        except (OSError, ValueError, Image.DecompressionBombError) as exc:
            raise GenerationError('参考图读取失败，请检查路径、格式和图片尺寸') from exc
        files = {'image': ('reference.png', pixels, 'image/png')}
        request = {'data': payload, 'files': files}
    with requests.Session() as api:
        api.trust_env = False
        response = api.post(
            endpoint, headers={'Authorization': 'Bearer ' + key},
            timeout=(15, 600), stream=True, allow_redirects=False, **request,
        )
        result = json.loads(read_response(response, 64 << 20))
    raw = image_bytes(result['data'][0])
    with Image.open(BytesIO(raw), formats=('PNG', 'JPEG', 'WEBP')) as source:
        source.load()
        image = source.convert('RGBA' if source.has_transparency_data else 'RGB')
        image.info.clear()
        with output.open('xb') as target:
            image.save(target, 'PNG')
    print(f'{output.resolve()}  {image.width} x {image.height}  {model}')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    action = parser.add_mutually_exclusive_group(required=True)
    action.add_argument('--set-key', action='store_true', help='交互式更新 Windows 凭据')
    action.add_argument('--prompt', help='图片提示词')
    parser.add_argument('--output', type=Path, help='新 PNG 文件路径')
    parser.add_argument('--reference', type=Path, help='用于图生图的单张 PNG、JPEG 或 WebP')
    parser.add_argument('--model', default=DEFAULT_MODEL)
    parser.add_argument('--size', help='接口支持的尺寸，例如 1024x1024')
    args = parser.parse_args()
    if args.set_key:
        if args.reference:
            parser.error('--reference 需要与 --prompt 一起使用')
        key = getpass('KenAPI API key: ').strip()
        if not key:
            parser.error('密钥不能为空')
        WinVaultKeyring().set_password(*CREDENTIAL, key)
        return
    if not args.output:
        parser.error('请指定 --output')
    try:
        generate(args.prompt, args.output, args.model, args.size, args.reference)
    except requests.RequestException as exc:
        parser.exit(1, f'网络请求失败（{type(exc).__name__}），未自动重试。\n')
    except GenerationError as exc:
        parser.exit(1, f'生图失败，{exc}。\n')
    except (OSError, ValueError, KeyError, IndexError, TypeError, AttributeError, Image.DecompressionBombError) as exc:
        parser.exit(1, f'图片响应或文件处理失败（{type(exc).__name__}）。\n')


if __name__ == '__main__':
    main()

from dataclasses import dataclass
from io import BytesIO

from PIL import Image, ImageOps, UnidentifiedImageError

from .config import (
    MAX_MEDICINE_IMAGE_BYTES,
    MAX_MEDICINE_IMAGE_DIMENSION,
    MAX_MEDICINE_IMAGE_PIXELS,
)


class InvalidMedicineImage(ValueError):
    pass


class MedicineImageTooLarge(ValueError):
    pass


class UnsupportedMedicineImage(ValueError):
    pass


@dataclass(frozen=True)
class SanitizedMedicineImage:
    data: bytes
    mime_type: str
    width: int
    height: int


def sanitize_medicine_image(
    data: bytes,
    declared_mime_type: str | None,
) -> SanitizedMedicineImage:
    if not data:
        raise InvalidMedicineImage
    if len(data) > MAX_MEDICINE_IMAGE_BYTES:
        raise MedicineImageTooLarge
    if declared_mime_type not in {"image/jpeg", "image/png"}:
        raise UnsupportedMedicineImage

    try:
        with Image.open(BytesIO(data)) as source:
            actual_format = source.format
            width, height = source.size
            _validate_dimensions(width, height)
            source.verify()

        with Image.open(BytesIO(data)) as source:
            _validate_dimensions(*source.size)
            image = ImageOps.exif_transpose(source)
            if actual_format == "PNG":
                expected_mime_type = "image/png"
            elif actual_format in {"JPEG", "JPG"}:
                expected_mime_type = "image/jpeg"
            else:
                raise UnsupportedMedicineImage
            if declared_mime_type != expected_mime_type:
                raise UnsupportedMedicineImage

            if "A" in image.getbands():
                rgba = image.convert("RGBA")
                rgb = Image.new("RGB", rgba.size, "white")
                rgb.paste(rgba, mask=rgba.getchannel("A"))
                image = rgb
            else:
                image = image.convert("RGB")

            output = BytesIO()
            image.save(output, format="JPEG", quality=88, optimize=True, exif=b"")
            sanitized = output.getvalue()
            if len(sanitized) > MAX_MEDICINE_IMAGE_BYTES:
                raise MedicineImageTooLarge
            return SanitizedMedicineImage(
                data=sanitized,
                mime_type="image/jpeg",
                width=image.width,
                height=image.height,
            )
    except (InvalidMedicineImage, MedicineImageTooLarge, UnsupportedMedicineImage):
        raise
    except (Image.DecompressionBombError, UnidentifiedImageError, OSError, ValueError):
        raise InvalidMedicineImage from None


def _validate_dimensions(width: int, height: int) -> None:
    if (
        width <= 0
        or height <= 0
        or width > MAX_MEDICINE_IMAGE_DIMENSION
        or height > MAX_MEDICINE_IMAGE_DIMENSION
        or width * height > MAX_MEDICINE_IMAGE_PIXELS
    ):
        raise MedicineImageTooLarge

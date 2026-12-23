from io import BytesIO

import pytest
from PIL import Image

from app.image_validation import (
    InvalidMedicineImage,
    MedicineImageTooLarge,
    UnsupportedMedicineImage,
    sanitize_medicine_image,
)


def _image_bytes(*, size=(320, 240), image_format="PNG", exif=None, color="white"):
    image = Image.new("RGB", size, color)
    output = BytesIO()
    options = {"format": image_format}
    if exif is not None:
        options["exif"] = exif
    image.save(output, **options)
    return output.getvalue()


def test_sanitization_reencodes_image_and_removes_exif():
    source = Image.new("RGB", (320, 240), "white")
    exif = Image.Exif()
    exif[0x010E] = "private note"
    encoded = BytesIO()
    source.save(encoded, format="JPEG", exif=exif)

    sanitized = sanitize_medicine_image(encoded.getvalue(), "image/jpeg")

    assert sanitized.mime_type == "image/jpeg"
    assert (sanitized.width, sanitized.height) == (320, 240)
    with Image.open(BytesIO(sanitized.data)) as result:
        assert not result.getexif()


def test_sanitization_rejects_mime_content_mismatch():
    with pytest.raises(UnsupportedMedicineImage):
        sanitize_medicine_image(_image_bytes(), "image/jpeg")


@pytest.mark.parametrize(
    "data",
    [b"", b"not an image", b"\x89PNG\r\n\x1a\ntruncated"],
)
def test_sanitization_rejects_corrupted_or_empty_images(data):
    with pytest.raises(InvalidMedicineImage):
        sanitize_medicine_image(data, "image/png")


def test_sanitization_rejects_excessive_dimensions():
    encoded = _image_bytes(size=(2049, 20))

    with pytest.raises(MedicineImageTooLarge):
        sanitize_medicine_image(encoded, "image/png")


def test_sanitization_rejects_unsupported_actual_format():
    encoded = _image_bytes(image_format="WEBP")

    with pytest.raises(UnsupportedMedicineImage):
        sanitize_medicine_image(encoded, "image/png")

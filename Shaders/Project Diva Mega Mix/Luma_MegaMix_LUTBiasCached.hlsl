RWTexture2D<float2> lutOut : register(u0); // TODO: rename file for Luma 1.5

cbuffer CB : register(b0)
{
  float exponent;
  float saturate_coeff;
  float saturate_power;
  float hdr_stops;
};

// https://www.desmos.com/calculator/u3bhz0bn62
[numthreads(64, 1, 1)]
void main(uint3 dtid: SV_DispatchThreadID)
{
  // lutOut[dtid.xy] = saturate_power; return; // debug test
  // const float exponent = gamma * scale * gamma_rate * 1.5f; // computed CPU-side

  if (dtid.x >= 512) return;

  if (dtid.x == 0) // always 0
  {
    lutOut[dtid.xy] = float2(0.0f, 0.0f);
    return;
  }

  float x = float(dtid.x) * (1.0f / 32.0f);
  float y = pow(1.0f - exp(-x), exponent);

  float shape = (y + y) - 1.0f;
  float saturate_power_eff = saturate_power;
  saturate_power_eff *= hdr_stops + 1; // respond to HDR stops
  shape = pow(abs(shape), pow(16.0f, saturate_power_eff));

  float bell = 1.0f - shape;
  float saturation = ((y * saturate_coeff) / x) * bell;
  lutOut[dtid.xy] = float2(y, saturation);
}
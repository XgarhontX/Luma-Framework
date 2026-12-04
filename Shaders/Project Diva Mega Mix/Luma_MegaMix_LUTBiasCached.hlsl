RWTexture2D<float2> lutOut : register(u0);

cbuffer CB : register(b0)
{
  float exponent;
  float saturate_coeff;
  float saturate_power;
  float hdr_stops;
};

[numthreads(64, 1, 1)]
void main(uint3 dtid: SV_DispatchThreadID)
{
  // lutOut[dtid.xy] = saturate_power; return; // debug test
  // const float exponent = gamma * scale * gamma_rate * 1.5f;

  if (dtid.x >= 512) return;

  if (dtid.x == 0) 
  {
    lutOut[dtid.xy] = float2(0.0f, 0.0f);
    return;
  }

  float x = float(dtid.x) * (1.0f / 32.0f);
  float y = pow(1.0f - exp(-x), exponent);

  float shape = (y + y) - 1.0f;
  float saturate_power_eff = saturate_power;
  saturate_power_eff *= hdr_stops + 1;
  #if 0
    // vanilla int loop
    for (int p = 0; p < saturate_power_eff; ++p) 
    {
      shape *= shape;
      shape *= shape;
      shape *= shape;
      shape *= shape;
    }
  #else
    // float goat
    shape = pow(abs(shape), pow(16.0f, saturate_power_eff));
  #endif

  float bell = 1.0f - shape;
  float saturation = ((y * saturate_coeff) / x) * bell;
  lutOut[dtid.xy] = float2(y, saturation);
}

//   float r1;
//
//   // Decode
//   r1.x = dtid.x; // x: input luminance (encoded)
//   r1.x /= LUT_CACHE_OUTPUT_SIZE; // unorm
//   r1.x *= LUT_CACHE_OUTPUT_SIZE / 512; // match LUT input range
//
//   // Sample
//   /*
//     Maybe Neutral LUT https://www.desmos.com/calculator/u3bhz0bn62
//     r1.x = Saturation (Rolls off to 0 way before 1)
//     r1.y = SDR Tonemapped Luma (Rolls off to 1 as it approaches 1)
//   */
//   float backUpY = r1.x;
//   r1.x = lutIn.SampleLevel(smp, float2(r1.x, 0), 0).y;
//   float satBeforeBias = r1.x;
//
//   // // early out: upward slope (aka looking back would be a loss)
//   // float satOneTexelEarlier = lutIn.SampleLevel(smp, float2(r1.x - (1.0f / 512.f), 0), 0).y;
//   // if (backUpY > satOneTexelEarlier) {
//   //   lutOut[dtid.xy] = r1.x;
//   //   return;
//   // }
//
//   // blowout reduction
//   {
//     float newSat = r1.x;
//
//     // Gaussian, soft-max biased towards higher saturation
//     {
//       float y = backUpY;
//       float satOrig = r1.x;
//
//       const int stepCount = 6;
//       const float stepMultiplier = (1.0f / 512.f) * (1.f / stepCount) * 2;
//       #if CUSTOM_LUT_BLOWOUT_GAUSSIAN_STOPS == 0 // sampling step size
//         float lutStep = stepMultiplier * GS.LUTGaussianBlurStep;
//       #else
//         // float lutStep = stepMultiplier * GS.LUTGaussianBlurStep * (log2(GS.TonemapperPeakCached / GS.TonemapperMaxExpectedCached) * 0.5f + 0.5f);
//         float lutStep = stepMultiplier * GS.LUTGaussianBlurStep * (HDR_STOPS * 0.5f + 0.5f);
//         // lutStep = min(lutStep, 10);
//       #endif
//       const float softMaxStr = GS.LUTGaussianBlurBias; // higher = stronger bias toward peak sat
//
//       float blurredSat = newSat, totalWeight = 1;
//       float satPrev = newSat;
//       [unroll] for (int k = -stepCount; k <= 0; k++)
//       {
//         float ySample = k * lutStep + y; // max(0/* .0430528375734 */, k * lutStep + y);
//         float sat = lutIn.SampleLevel(smp, float2(ySample, 0), 0).y;
//
//         if (sat <= satPrev)
//         {
//           lutStep *= 0.66f;
//           continue;
//         }
//
//         float w = exp(-0.5f * (k * k)) * exp(sat * softMaxStr); // gaussian * soft-max bias
//         blurredSat += sat * w;
//         totalWeight += w;
//         satPrev = sat;
//       }
//       newSat = blurredSat / totalWeight;
//     }
//
//     // newSat = max(newSat, DVS1);
//
//     // high pass (else, shadows may change luminance)
//     {
//       float hp = backUpY;
//       hp *= 8;
//       hp = pow(hp, 2.5f);
//       hp = saturate(hp);
//       r1.x = lerp(satBeforeBias, newSat, hp);
//     }
//   }
//
//   // x: biased saturation, y: unaltered rolled off luminance
//   lutOut[dtid.xy] = r1.x;





// #include <iostream>
// #include <array>
// #include <cmath>
// #include <cstdio>
// #include <algorithm>
//
// #define LUT_SIZE 512
//
// struct LUTResult
// {
//    float2 lut[LUT_SIZE]; // luminance, chrominance
//    int index_highest_sat;
//    float highest_saturation;
//
//    bool IsClippedLuminance() { return lut[index_highest_sat].luminance < 1.0f; } // rolloff never reached 1
//    bool IsClippedSaturation() { return lut[index_highest_sat].saturation > 0.0f; } // decay never ended
// };
// LUTResult Tonemapper(
//    float gamma, // Render::gamma
//    float gamma_rate, // Render::gammaRate
//    float scale, // Data::field_9F8[1]
//    float saturate_coeff, // Render::saturate_coeff[Render::saturate_select]
//    float saturate_power, // Render::saturate_power
// )
// {
//    auto r = LUTResult{};
//    
//    // safety/clamp
//    scale = std::clamp(scale, 0.1f, 1.0f);
//    
//    const float exponent = gamma * scale * gamma_rate * 1.5f; // 1.5 from 0x140ccd0a0
//    for (int i = 1; i < LUT_SIZE; i++) // 0 always 0,0 
//    {
//       const float x = static_cast<float>(i) * (1/32.f); // scaling, fudge prob since HLSL doesn't replicate
//       const float y = std::pow(1.0f - std::exp(-x), exponent); // luminance
//       
//       float shape = (y + y) - 1.0f;
//       shape = abs(shape);
//       shape = /*pow(shape, pow(4.f, saturate_power + 1.f))*/; // for (int p = 0; p < saturate_power; p++) shape = shape * shape * shape * shape;
//       
//       const float bell = 1.0f - shape;
//       float saturation = ((y * saturate_coeff) / x) * bell;
//       r.lut[i] = {y, saturation};
// 
//       if (r.lut[i].saturation > r.highest_saturation)
//       {
//          r.highest_saturation = r.lut[i].saturation;
//          r.index_highest_sat = i;
//       }
//    }
//    
//    return r;
// }
// 
// int main()
// {
//    float gamma = 1.f;
//    float gamma_rate = 1.f;
//    float scale = 1.f;
//    float saturate_coeff = 1.f;
//    float saturate_power = 1.f;
//    int index_highest_sat;
//    float highest_saturation;
//    
//    auto r = Tonemapper(gamma, gamma_rate, scale, saturate_coeff, saturate_power, index_highest_sat, highest_saturation);
// 
//    std::printf("Is Clipped Luminance: %d\n", r.IsClippedLuminance());
//    std::printf("Is Clipped Saturation: %d\n", r.IsClippedSaturation());
// 
//    std::printf("Highest Saturation Index: %d\n", index_highest_sat);
//    std::printf("Highest Saturation Value: %f\n", highest_saturation);
// 
//    std::printf("\n");
// 
//    std::printf("Indices:\n");
//    std::printf("[");
//    for (int i = 0; i < LUT_SIZE; i++)
//    {
//       std::printf("%d", i);
//       if (i < LUT_SIZE - 1) std::printf(", ");
//    }
//    std::printf("]");
// 
//    std::printf("\n");
// 
//    std::printf("Luminance:\n");
//    std::printf("[");
//    for (int i = 0; i < LUT_SIZE; i++)
//    {
//       std::printf("%f", r[i].luminance);
//       if (i < LUT_SIZE - 1) std::printf(", ");
//    }
//    std::printf("]");
// 
//    std::printf("\nSaturation:\n");
//    std::printf("[");
//    for (int i = 0; i < LUT_SIZE; i++)
//    {
//       std::printf("%f", r[i].saturation);
//       if (i < LUT_SIZE - 1) std::printf(", ");
//    }
//    std::printf("]");
// }
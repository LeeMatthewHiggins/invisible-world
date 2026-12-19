/// Existing floating-point thresholds, separated by the quantity being tested.
/// These retain the solver's established values and are not interchangeable.
abstract final class VisibilityTolerance {
  /// Difference between unit surface normals (dimensionless).
  static const coplanarNormal = 1e-12;

  /// Signed corner triple product with a world-space edge (world units).
  static const cornerSense = 1e-7;

  /// Magnitude of an eye/edge cross product (world units squared).
  static const contourArea = 1e-10;

  /// Distance from a point to a normalized contour plane (world units).
  static const contourPlaneDistance = 1e-7;

  /// Squared magnitude of ray × edge (world units to the fourth power).
  static const parallelCrossSquared = 1e-12;

  /// Figure 5 preceding-point displacement along the target (world units).
  static const precedingPointDistance = 1e-5;

  /// Allowed overrun of the contour's segment parameter (dimensionless).
  static const segmentParameterPadding = 1e-8;

  /// Contour endpoint classification and eye-ray depth exclusion (dimensionless).
  static const endpointParameter = 1e-7;

  /// Grouping of coincident target-edge event parameters (dimensionless).
  static const eventParameterMerge = 1e-12;
}
